import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dartcv4/dartcv.dart' as cv;
import 'package:omr_kit/omr_kit.dart';
import 'package:omr_kit/src/generator/sheet_drawing.dart';
import 'package:omr_kit/src/layout/sheet_layout.dart';
import 'package:omr_kit/src/scanner/geometry.dart';

/// What a student filled in.
class FilledSheet {
  FilledSheet(
    this.template, {
    required this.answers,
    this.roll = '',
    this.set = 'A',
    this.testId = 'T101',
    this.partial = const {},
  });

  /// Random but reproducible answers: one option for every question.
  factory FilledSheet.random(OmrTemplate template, {int seed = 1}) {
    final random = math.Random(seed);
    return FilledSheet(
      template,
      answers: {
        for (var q = 1; q <= template.questions; q++)
          q: {random.nextInt(template.options)},
      },
      roll: [
        for (var i = 0; i < template.rollDigits; i++) random.nextInt(10),
      ].join(),
      set: OmrTemplate.letterFor(random.nextInt(template.sets)),
    );
  }

  final OmrTemplate template;
  final Map<int, Set<int>> answers;
  final String roll;
  final String set;
  final String testId;

  /// Deliberately bad marks as question to (option, covered share 0..1).
  final Map<int, (int, double)> partial;

  FilledSheet withAnswers(Map<int, Set<int>> changed) => FilledSheet(
    template,
    answers: {...answers, ...changed},
    roll: roll,
    set: set,
    testId: testId,
    partial: partial,
  );
}

/// How marks look on paper.
class Pen {
  const Pen(this.minGray, this.maxGray);

  static const Pen ink = Pen(20, 60);
  static const Pen pencil = Pen(70, 120);
  static const Pen lightPencil = Pen(125, 155);

  final int minGray;
  final int maxGray;
}

const double _scale = 10; // Pixels per millimetre of the drawn sheet.

/// Draws a page exactly as the PDF generator does, then fills the bubbles the
/// way people do: off-centre, not quite round and not equally dark.
cv.Mat drawFilledPage(
  FilledSheet sheet, {
  int page = 1,
  Pen pen = Pen.ink,
  int seed = 7,
}) {
  final layout = SheetLayout.of(sheet.template).pages[page - 1];
  final image = cv.Mat.fromScalar(
    (SheetMetrics.pageHeight * _scale).round(),
    (SheetMetrics.pageWidth * _scale).round(),
    cv.MatType.CV_8UC1,
    cv.Scalar.all(255),
  );
  drawSheetPage(
    sheet.template,
    layout,
    title: 'Science Test',
    testId: sheet.testId,
  ).forEach((op) => _draw(image, op));
  fillBubbles(image, sheet, layout, pen: pen, seed: seed, scale: _scale);
  return image;
}

/// Fills the chosen bubbles on any rendering of [layout].
void fillBubbles(
  cv.Mat image,
  FilledSheet sheet,
  PageLayout layout, {
  required double scale,
  Pen pen = Pen.ink,
  int seed = 7,
}) {
  final random = math.Random(seed);
  double vary(double range) => (random.nextDouble() * 2 - 1) * range;
  void mark(BubbleSpot b) {
    final gray = pen.minGray + random.nextInt(pen.maxGray - pen.minGray + 1);
    cv.ellipse(
      image,
      cv.Point(
        ((b.x + vary(0.3)) * scale).round(),
        ((b.y + vary(0.3)) * scale).round(),
      ),
      cv.Point(
        (b.radius * (1 + vary(0.1)) * scale).round(),
        (b.radius * (1 + vary(0.1)) * scale).round(),
      ),
      random.nextDouble() * 180,
      0,
      360,
      cv.Scalar.all(gray.toDouble()),
      thickness: -1,
      lineType: cv.LINE_AA,
    );
  }

  for (final row in layout.questions) {
    for (final option in sheet.answers[row.question] ?? const <int>{}) {
      mark(row.bubbles[option]);
    }
    final bad = sheet.partial[row.question];
    if (bad != null) {
      final b = row.bubbles[bad.$1];
      final r = b.radius * scale;
      cv.rectangle(
        image,
        cv.Rect(
          (b.x * scale - r).round(),
          (b.y * scale + r - 2 * r * bad.$2).round(),
          (2 * r).round(),
          (2 * r * bad.$2).round(),
        ),
        cv.Scalar.all(40),
        thickness: -1,
      );
    }
  }
  for (var i = 0; i < sheet.roll.length; i++) {
    mark(layout.rollDigits[i][int.parse(sheet.roll[i])]);
  }
  if (layout.sets.isNotEmpty && sheet.set.isNotEmpty) {
    mark(layout.sets[sheet.template.setLabels.indexOf(sheet.set)]);
  }
}

void _draw(cv.Mat image, DrawOp op) {
  int px(double mm) => (mm * _scale).round();
  final color = cv.Scalar.all(op.gray * 255);
  switch (op) {
    case FillRectOp():
      cv.rectangle(
        image,
        cv.Rect(
          px(op.x),
          px(op.y),
          px(op.x + op.width) - px(op.x),
          px(op.y + op.height) - px(op.y),
        ),
        color,
        thickness: -1,
      );
    case StrokeRectOp():
      cv.rectangle(
        image,
        cv.Rect(px(op.x), px(op.y), px(op.width), px(op.height)),
        color,
        thickness: math.max(1, px(op.line)),
      );
    case CircleOp():
      cv.circle(
        image,
        cv.Point(px(op.x), px(op.y)),
        px(op.radius),
        color,
        thickness: op.line == null ? -1 : math.max(1, px(op.line!)),
        lineType: cv.LINE_AA,
      );
    case LineOp():
      cv.line(
        image,
        cv.Point(px(op.x1), px(op.y1)),
        cv.Point(px(op.x2), px(op.y2)),
        color,
        thickness: math.max(1, px(op.line)),
        lineType: cv.LINE_AA,
      );
    case TextOp():
      // Hershey capitals are 21 units high at scale 1.
      final height = op.size * 0.72 * 25.4 / 72 * _scale;
      final fontScale = height / 21;
      final (size, _) = cv.getTextSize(
        op.text,
        cv.FONT_HERSHEY_SIMPLEX,
        fontScale,
        2,
      );
      final x = switch (op.anchor) {
        TextAnchor.left => px(op.x),
        TextAnchor.center => px(op.x) - size.width ~/ 2,
        TextAnchor.right => px(op.x) - size.width,
      };
      cv.putText(
        image,
        op.text,
        cv.Point(x, px(op.y)),
        cv.FONT_HERSHEY_SIMPLEX,
        fontScale,
        color,
        thickness: op.bold ? 4 : 2,
        lineType: cv.LINE_AA,
      );
  }
}

/// Which way the paper bends.
enum Curl { dome, sideways, lengthways, diagonal }

/// How the photo was taken.
class Shot {
  const Shot({
    this.width = 2400,
    this.height = 3200,
    this.rotation = 0,
    this.tilt = (0, 0),
    this.fillFrame = 0.9,
    this.shadow = false,
    this.hardShadow = false,
    this.blurMm = 0,
    this.motionMm = 0,
    this.noise = 4,
    this.curlMm = 0,
    this.curl = Curl.dome,
    this.background = 70,
    this.jpegQuality = 88,
  });

  final int width;
  final int height;

  /// Degrees clockwise.
  final double rotation;

  /// Perspective strength in x and y, around 0.2 for a careless photo.
  final (double, double) tilt;

  /// Share of the frame the sheet covers.
  final double fillFrame;
  final bool shadow;
  final bool hardShadow;

  /// Out-of-focus blur as a standard deviation on the sheet.
  final double blurMm;

  /// Length of a horizontal camera shake on the sheet.
  final double motionMm;

  /// Standard deviation of the sensor noise in grey levels.
  final double noise;

  /// How far curled paper moves the middle of the page.
  final double curlMm;
  final Curl curl;
  final double background;
  final int jpegQuality;
}

/// Takes a photo of [sheet] and returns the JPEG bytes.
Uint8List photograph(cv.Mat sheet, [Shot shot = const Shot()]) {
  var page = sheet;
  final sheetScale = sheet.cols / SheetMetrics.pageWidth;
  if (shot.curlMm > 0) {
    page = _curl(page, shot.curlMm * sheetScale, shot.curl);
  }

  // Where the sheet corners land in the photo.
  const ratio = SheetMetrics.pageHeight / SheetMetrics.pageWidth;
  final angle = shot.rotation * math.pi / 180;
  final (tx, ty) = shot.tilt;
  P project(double u, double v) {
    final x = u * math.cos(angle) - v * ratio * math.sin(angle);
    final y = u * math.sin(angle) + v * ratio * math.cos(angle);
    final w = 1 + tx * x + ty * y;
    return P(x / w, y / w);
  }

  final raw = [
    project(-0.5, -0.5),
    project(0.5, -0.5),
    project(0.5, 0.5),
    project(-0.5, 0.5),
  ];
  final minX = raw.map((p) => p.x).reduce(math.min);
  final maxX = raw.map((p) => p.x).reduce(math.max);
  final minY = raw.map((p) => p.y).reduce(math.min);
  final maxY = raw.map((p) => p.y).reduce(math.max);
  final fit =
      shot.fillFrame *
      math.min(shot.width / (maxX - minX), shot.height / (maxY - minY));
  final corners = [
    for (final p in raw)
      P(
        shot.width / 2 + (p.x - (minX + maxX) / 2) * fit,
        shot.height / 2 + (p.y - (minY + maxY) / 2) * fit,
      ),
  ];
  final w = page.cols - 1.0;
  final h = page.rows - 1.0;
  final transform = Homography.fit([
    const P(0, 0),
    P(w, 0),
    P(w, h),
    P(0, h),
  ], corners)!;
  final pxPerMm = corners[0].distanceTo(corners[1]) / SheetMetrics.pageWidth;

  // Averages source pixels before shrinking, as a lens and sensor do.
  final shrink = sheetScale / pxPerMm;
  if (shrink > 1.2) page = cv.gaussianBlur(page, (0, 0), shrink * 0.4);

  final desk = _desk(shot);
  var photo = cv.warpPerspective(
    page,
    cv.Mat.fromList(3, 3, cv.MatType.CV_64FC1, transform.m),
    (shot.width, shot.height),
    dst: desk,
    borderMode: cv.BORDER_TRANSPARENT,
  );
  if (shot.shadow || shot.hardShadow) photo = _light(photo, shot);
  if (shot.blurMm > 0) {
    photo = cv.gaussianBlur(photo, (0, 0), shot.blurMm * pxPerMm);
  }
  if (shot.motionMm > 0) {
    photo = cv.blur(photo, (math.max(1, (shot.motionMm * pxPerMm).round()), 1));
  }
  if (shot.noise > 0) photo = _addNoise(photo, shot.noise);
  final (ok, bytes) = cv.imencode(
    '.jpg',
    photo,
    params: cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, shot.jpegQuality]),
  );
  if (!ok) throw StateError('Could not encode the photo');
  return bytes;
}

cv.Mat _desk(Shot shot) {
  final small = cv.Mat.zeros(
    shot.height ~/ 40,
    shot.width ~/ 40,
    cv.MatType.CV_8UC1,
  );
  cv.randn(small, cv.Scalar.all(shot.background), cv.Scalar.all(14));
  return cv.resize(small, (
    shot.width,
    shot.height,
  ), interpolation: cv.INTER_CUBIC);
}

/// Multiplies by uneven light: a slope over the page and, if asked for, the
/// sharp shadow of a hand or phone.
cv.Mat _light(cv.Mat photo, Shot shot) {
  final values = photo.data;
  final cols = photo.cols;
  for (var y = 0; y < photo.rows; y++) {
    final v = y / photo.rows;
    for (var x = 0; x < cols; x++) {
      final u = x / cols;
      var light = shot.shadow ? 1.0 - 0.55 * (0.6 * u + 0.4 * v) : 1.0;
      if (shot.hardShadow && u + 0.35 * v > 0.72) light *= 0.5;
      final i = y * cols + x;
      values[i] = (values[i] * light).round();
    }
  }
  return photo;
}

cv.Mat _addNoise(cv.Mat photo, double sigma) {
  final noise = cv.Mat.zeros(photo.rows, photo.cols, cv.MatType.CV_16SC1);
  cv.randn(noise, cv.Scalar.all(0), cv.Scalar.all(sigma));
  return cv
      .add(photo.convertTo(cv.MatType.CV_16SC1), noise)
      .convertTo(cv.MatType.CV_8UC1);
}

cv.Mat _curl(cv.Mat page, double shiftPx, Curl curl) {
  final rows = page.rows;
  final cols = page.cols;
  final mapX = cv.Mat.zeros(rows, cols, cv.MatType.CV_32FC1);
  final mapY = cv.Mat.zeros(rows, cols, cv.MatType.CV_32FC1);
  final xs = mapX.data.buffer.asFloat32List(mapX.data.offsetInBytes);
  final ys = mapY.data.buffer.asFloat32List(mapY.data.offsetInBytes);
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < cols; x++) {
      final i = y * cols + x;
      final u = x / cols;
      final v = y / rows;
      final bend = switch (curl) {
        Curl.dome => math.sin(math.pi * u) * math.sin(math.pi * v),
        Curl.sideways => math.sin(math.pi * u),
        Curl.lengthways => math.sin(math.pi * v),
        Curl.diagonal => math.sin(math.pi * (u + v) / 2),
      };
      final sag = bend * shiftPx;
      xs[i] = x + sag * 0.6;
      ys[i] = y + sag;
    }
  }
  return cv.remap(
    page,
    mapX,
    mapY,
    cv.INTER_LINEAR,
    borderMode: cv.BORDER_REPLICATE,
  );
}
