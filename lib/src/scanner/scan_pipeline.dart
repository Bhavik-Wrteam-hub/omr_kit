// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:dartcv4/dartcv.dart' as cv;

import '../generator/sheet_code.dart';
import '../layout/sheet_layout.dart';
import '../models/omr_exception.dart';
import '../models/omr_result.dart';
import '../models/omr_template.dart';
import 'bubble_reader.dart';
import 'flat_page.dart';
import 'geometry.dart';
import 'marker_finder.dart';
import 'omr_scan_config.dart';
import 'qr_reader.dart';

/// Lowest usable resolution in pixels per millimetre of sheet. Below it, a
/// module of the QR code is smaller than two pixels.
const double _minResolution = 3.2;

/// Larger photos are reduced first; more pixels do not improve the reading.
const int _maxPhotoSide = 4096;

/// Reads one photo. Runs synchronously, so call it from a background isolate.
OmrResult scanPhoto(
  Uint8List bytes,
  OmrTemplate template,
  OmrScanConfig config, {
  int? page,
}) {
  final (gray, photoSize) = _decode(bytes);
  final pageToImage = findSheet(gray);
  if (pageToImage == null) {
    throw _looksBlurred(gray)
        ? const OmrException(
            OmrErrorCode.imageBlurred,
            'The photo is too blurred to find the sheet.',
          )
        : const OmrException(
            OmrErrorCode.markersNotFound,
            'The four corner markers were not found. The whole sheet must be '
            'visible.',
          );
  }
  _checkResolution(pageToImage);

  final flat = FlatPage.build(gray, pageToImage);
  final blur = flat.measureBlur();
  if (blur > config.maxBlur) {
    throw OmrException(
      OmrErrorCode.imageBlurred,
      'The photo is too blurred: ${blur.toStringAsFixed(2)} mm on the sheet, '
      'the limit is ${config.maxBlur} mm.',
    );
  }

  final code = _readCode(flat, template);
  final pageNumber = code?.page ?? page ?? (template.pageCount == 1 ? 1 : null);
  if (pageNumber == null) {
    throw const OmrException(
      OmrErrorCode.wrongTemplate,
      'The QR code is not readable, so it is not known which page of the '
      'template this is.',
    );
  }
  RangeError.checkValueInInterval(pageNumber, 1, template.pageCount, 'page');

  final layout = SheetLayout.of(template).pages[pageNumber - 1];
  final measured = measureBubbles(flat, layout);
  if (code == null && measured.outlineShare < 0.7) {
    throw OmrException(
      OmrErrorCode.wrongTemplate,
      'Only ${(measured.outlineShare * 100).round()}% of the bubbles are where '
      'the template expects them. The sheet belongs to another template, or '
      'the paper is not flat.',
    );
  }

  final toPhoto = photoSize.width / gray.cols;
  final scale = FillScale.of(measured, config);
  OmrBubble bubble(BubbleMeasurement m, String label) {
    final p = pageToImage.apply(m.x, m.y);
    return OmrBubble(
      label: label,
      fill: scale.fill(m.darkness),
      visible: m.visible,
      pagePosition: Offset(
        m.x / SheetMetrics.pageWidth,
        m.y / SheetMetrics.pageHeight,
      ),
      imagePosition: Offset((p.x + 0.5) * toPhoto, (p.y + 0.5) * toPhoto),
      radius: m.spot.radius / SheetMetrics.pageWidth,
    );
  }

  OmrReading reading(List<BubbleMeasurement> group, List<String> labels) {
    final (status, selected, confidence) = scale.decide(group);
    return OmrReading(
      status: status,
      selected: selected,
      confidence: confidence,
      bubbles: List.unmodifiable([
        for (var i = 0; i < group.length; i++) bubble(group[i], labels[i]),
      ]),
    );
  }

  final digits = [for (var d = 0; d < 10; d++) '$d'];
  final groups = measured.groups.iterator;
  List<BubbleMeasurement> next() => (groups..moveNext()).current;
  return OmrResult(
    template: template,
    testId: code?.testId,
    rollDigits: List.unmodifiable([
      for (final _ in layout.rollDigits) reading(next(), digits),
    ]),
    setReading: layout.sets.isEmpty
        ? null
        : reading(next(), template.setLabels),
    answers: List.unmodifiable([
      for (final row in layout.questions)
        () {
          final r = reading(next(), template.optionLabels);
          return OmrAnswer(
            question: row.question,
            status: r.status,
            selected: r.selected,
            bubbles: r.bubbles,
            confidence: r.confidence,
          );
        }(),
    ]),
    pages: List.unmodifiable([
      OmrPage(
        page: pageNumber,
        photoSize: photoSize,
        verified: code != null,
        image: config.includePageImage
            ? _encode(flat.image, config.pageImageQuality)
            : null,
      ),
    ]),
  );
}

(cv.Mat, Size) _decode(Uint8List bytes) {
  const problem = OmrException(
    OmrErrorCode.invalidImage,
    'The bytes are not an image this device can read. JPEG, PNG and WebP are '
    'supported.',
  );
  if (bytes.isEmpty) throw problem;
  final cv.Mat gray;
  try {
    // Applies the EXIF rotation, like Flutter's own image widgets.
    gray = cv.imdecode(bytes, cv.IMREAD_GRAYSCALE);
  } on cv.CvException {
    throw problem;
  }
  if (gray.isEmpty) throw problem;
  final size = Size(gray.cols.toDouble(), gray.rows.toDouble());
  final longSide = math.max(gray.cols, gray.rows);
  if (math.min(gray.cols, gray.rows) < 300) {
    throw OmrException(
      OmrErrorCode.invalidImage,
      'The image is too small: ${gray.cols} x ${gray.rows} pixels.',
    );
  }
  if (longSide <= _maxPhotoSide) return (gray, size);
  final factor = _maxPhotoSide / longSide;
  return (
    cv.resize(gray, (
      (gray.cols * factor).round(),
      (gray.rows * factor).round(),
    ), interpolation: cv.INTER_AREA),
    size,
  );
}

void _checkResolution(Homography pageToImage) {
  final corners = [
    for (final (x, y) in SheetMetrics.markers) pageToImage.apply(x, y),
  ];
  var lowest = double.infinity;
  for (var i = 0; i < 4; i++) {
    final (ax, ay) = SheetMetrics.markers[i];
    final (bx, by) = SheetMetrics.markers[(i + 1) % 4];
    final pixels = corners[i].distanceTo(corners[(i + 1) % 4]);
    lowest = math.min(lowest, pixels / P(ax, ay).distanceTo(P(bx, by)));
  }
  if (lowest < _minResolution) {
    throw OmrException(
      OmrErrorCode.invalidImage,
      'The sheet is too small in the photo: ${lowest.toStringAsFixed(1)} '
      'pixels per millimetre, at least $_minResolution are needed.',
    );
  }
}

SheetCode? _readCode(FlatPage flat, OmrTemplate template) {
  final text = readSheetQr(flat);
  if (text == null) return null;
  final code = SheetCode.tryParse(text);
  if (code == null) {
    throw const OmrException(
      OmrErrorCode.wrongTemplate,
      'The QR code was not created by omr_kit.',
    );
  }
  if (!code.matches(template) || code.page > template.pageCount) {
    throw OmrException(
      OmrErrorCode.wrongTemplate,
      'The sheet has ${code.questions} questions, ${code.options} options, '
      '${code.rollDigits} roll digits and ${code.sets} sets '
      '(layout ${code.layoutVersion}), which does not match $template.',
    );
  }
  return code;
}

/// Whether even the strongest edges of a photo without markers are soft.
bool _looksBlurred(cv.Mat gray) {
  final factor = math.max(1.0, math.max(gray.cols, gray.rows) / 1000);
  final small = cv.resize(gray, (
    (gray.cols / factor).round(),
    (gray.rows / factor).round(),
  ), interpolation: cv.INTER_AREA);
  final values = small.data;
  final width = small.cols;
  final histogram = List<int>.filled(256, 0);
  final slopes = List<int>.filled(256, 0);
  for (var i = 0; i < values.length; i++) {
    histogram[values[i]]++;
    final x = i % width;
    if (x == 0 || x == width - 1) continue;
    if (i < width || i >= values.length - width) continue;
    final gx = (values[i + 1] - values[i - 1]).abs();
    final gy = (values[i + width] - values[i - width]).abs();
    slopes[math.max(gx, gy)]++;
  }
  int level(List<int> counts, double share) {
    final total = counts.fold(0, (a, b) => a + b);
    var seen = 0;
    for (var v = 0; v < counts.length; v++) {
      seen += counts[v];
      if (seen >= total * share) return v;
    }
    return counts.length - 1;
  }

  final contrast = level(histogram, 0.995) - level(histogram, 0.005);
  if (contrast < 40) return false; // Nothing to see at all, not blur.
  // Slopes span two pixels.
  final steepest = math.max(level(slopes, 0.9995) / 2, 0.5);
  return contrast / steepest > 5.5;
}

Uint8List? _encode(cv.Mat image, int quality) {
  final (ok, bytes) = cv.imencode(
    '.jpg',
    image,
    params: cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, quality]),
  );
  return ok ? bytes : null;
}
