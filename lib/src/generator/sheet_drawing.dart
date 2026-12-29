// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:convert';

import 'package:pdf/widgets.dart'
    show Barcode, BarcodeBar, BarcodeQRCorrectionLevel;

import '../layout/sheet_layout.dart';
import '../models/omr_template.dart';
import 'sheet_code.dart';

/// One thing to draw. Lengths are millimetres from the top left of the page,
/// [gray] runs from 0 (black) to 1 (white).
sealed class DrawOp {
  const DrawOp(this.gray);

  final double gray;
}

class FillRectOp extends DrawOp {
  const FillRectOp(this.x, this.y, this.width, this.height, super.gray);

  final double x;
  final double y;
  final double width;
  final double height;
}

class StrokeRectOp extends DrawOp {
  const StrokeRectOp(
    this.x,
    this.y,
    this.width,
    this.height,
    this.line,
    super.gray,
  );

  final double x;
  final double y;
  final double width;
  final double height;
  final double line;
}

/// A circle. A [line] of null means filled.
class CircleOp extends DrawOp {
  const CircleOp(this.x, this.y, this.radius, this.line, super.gray);

  final double x;
  final double y;
  final double radius;
  final double? line;
}

class LineOp extends DrawOp {
  const LineOp(this.x1, this.y1, this.x2, this.y2, this.line, super.gray);

  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double line;
}

enum TextAnchor { left, center, right }

/// Text whose baseline is at [y]. [size] is in points.
class TextOp extends DrawOp {
  const TextOp(
    this.text,
    this.x,
    this.y,
    this.size, {
    this.anchor = TextAnchor.left,
    this.bold = false,
    this.maxWidth,
    double gray = 0,
  }) : super(gray);

  final String text;
  final double x;
  final double y;
  final double size;
  final TextAnchor anchor;
  final bool bold;

  /// Shrinks the text until it fits, in millimetres.
  final double? maxWidth;
}

/// Everything printed on one page, independent of the output format.
///
/// The PDF writer draws this list. Tests draw the same list into an image, so
/// both always show the same sheet.
List<DrawOp> drawSheetPage(
  OmrTemplate template,
  PageLayout layout, {
  required String title,
  required String testId,
}) => [
  ..._markers(),
  ..._qrCode(SheetCode.of(template, page: layout.page, testId: testId)),
  ..._header(layout, title, testId),
  if (layout.rollDigits.isNotEmpty) ..._rollNumber(layout),
  if (layout.sets.isNotEmpty) ..._sets(template, layout),
  if (layout.rollDigits.isNotEmpty || layout.sets.isNotEmpty)
    ..._instructions(template),
  ..._questions(template, layout),
  TextOp(
    'Fill one bubble completely with a dark pen or pencil. '
    'Keep all four corner squares visible in the photo.',
    SheetMetrics.pageWidth / 2,
    286,
    7.5,
    anchor: TextAnchor.center,
    gray: 0.35,
  ),
];

const double _outline = 0.3;
const double _outlineGray = 0.15;
const double _labelGray = 0.55;

Iterable<DrawOp> _markers() sync* {
  const size = SheetMetrics.markerSize;
  const hole = SheetMetrics.markerHole;
  for (var i = 0; i < SheetMetrics.markers.length; i++) {
    final (x, y) = SheetMetrics.markers[i];
    yield FillRectOp(x - size / 2, y - size / 2, size, size, 0);
    if (i > 0) yield FillRectOp(x - hole / 2, y - hole / 2, hole, hole, 1);
  }
}

Iterable<DrawOp> _qrCode(SheetCode code) sync* {
  const modules = SheetMetrics.qrModules;
  const scale = SheetMetrics.qrSize / modules;
  final elements =
      Barcode.qrCode(
        typeNumber: SheetMetrics.qrVersion,
        errorCorrectLevel: BarcodeQRCorrectionLevel.medium,
      ).makeBytes(
        utf8.encode(code.encode()),
        width: modules.toDouble(),
        height: modules.toDouble(),
      );
  for (final e in elements) {
    if (e is! BarcodeBar || !e.black) continue;
    yield FillRectOp(
      SheetMetrics.qrLeft + e.left * scale,
      SheetMetrics.qrTop + e.top * scale,
      e.width * scale,
      e.height * scale,
      0,
    );
  }
}

Iterable<DrawOp> _header(PageLayout layout, String title, String testId) sync* {
  const left = 20.0;
  const right = SheetMetrics.qrLeft - 5;
  yield TextOp(title, left, 14, 16, bold: true, maxWidth: right - left);
  yield TextOp(
    layout.pageCount == 1
        ? 'Test ID: $testId'
        : 'Test ID: $testId     Page ${layout.page} of ${layout.pageCount}',
    left,
    20,
    10,
    maxWidth: right - left,
  );
  yield const TextOp('Name', left, 30, 9);
  yield const LineOp(left + 10, 30.5, 112, 30.5, 0.25, 0.3);
  yield const TextOp('Date', 117, 30, 9);
  yield const LineOp(126, 30.5, right, 30.5, 0.25, 0.3);
}

Iterable<DrawOp> _bubble(BubbleSpot spot, String label) sync* {
  yield CircleOp(spot.x, spot.y, spot.radius, _outline, _outlineGray);
  final size = spot.diameter * 1.45;
  yield TextOp(
    label,
    spot.x,
    // Capital letters are about 0.72 of the font size high.
    spot.y + size * 0.72 / 2 * 25.4 / 72,
    size,
    anchor: TextAnchor.center,
    gray: _labelGray,
  );
}

Iterable<DrawOp> _writeInBox(double x) sync* {
  yield StrokeRectOp(x - 2.7, SheetMetrics.bodyTop + 4.6, 5.4, 6.4, 0.25, 0.3);
}

Iterable<DrawOp> _rollNumber(PageLayout layout) sync* {
  final left = layout.rollDigits.first.first.x - SheetMetrics.idDiameter / 2;
  yield TextOp(
    layout.rollDigits.length < 4 ? 'ROLL' : 'ROLL NUMBER',
    left,
    SheetMetrics.bodyTop + 3,
    8,
    bold: true,
  );
  for (final column in layout.rollDigits) {
    yield* _writeInBox(column.first.x);
    for (var digit = 0; digit < column.length; digit++) {
      yield* _bubble(column[digit], '$digit');
    }
  }
}

Iterable<DrawOp> _sets(OmrTemplate template, PageLayout layout) sync* {
  final x = layout.sets.first.x;
  yield TextOp(
    'SET',
    x,
    SheetMetrics.bodyTop + 3,
    8,
    anchor: TextAnchor.center,
    bold: true,
  );
  yield* _writeInBox(x);
  for (var i = 0; i < layout.sets.length; i++) {
    yield* _bubble(layout.sets[i], template.setLabels[i]);
  }
}

Iterable<DrawOp> _instructions(OmrTemplate template) sync* {
  final left = SheetLayout.setLeft(template) + 14;
  const top = SheetMetrics.bodyTop;
  yield TextOp('HOW TO FILL', left, top + 3, 8, bold: true);
  final lines = [
    'Fill the bubble completely.',
    'Mark one bubble per question.',
    'Erase changes fully.',
    'Do not mark near the corner squares.',
  ];
  for (var i = 0; i < lines.length; i++) {
    yield TextOp(lines[i], left, top + 9 + i * 5, 8, gray: 0.2);
  }
  const y = top + 33.0;
  yield TextOp('Right', left, y + 1, 8, gray: 0.2);
  yield CircleOp(left + 14, y, 2.3, null, 0);
  yield TextOp('Wrong', left, y + 8, 8, gray: 0.2);
  yield CircleOp(left + 14, y + 7, 2.3, _outline, _outlineGray);
  yield LineOp(left + 12.6, y + 5.6, left + 15.4, y + 8.4, 0.4, 0);
  yield LineOp(left + 15.4, y + 5.6, left + 12.6, y + 8.4, 0.4, 0);
  yield CircleOp(left + 21, y + 7, 2.3, _outline, _outlineGray);
  yield CircleOp(left + 21, y + 7, 0.9, null, 0);
}

Iterable<DrawOp> _questions(OmrTemplate template, PageLayout layout) sync* {
  final labels = template.optionLabels;
  for (final row in layout.questions) {
    final first = row.bubbles.first;
    yield TextOp(
      '${row.question}',
      first.x - first.radius - 1.6,
      first.y + 1.15,
      9,
      anchor: TextAnchor.right,
    );
    for (var i = 0; i < row.bubbles.length; i++) {
      yield* _bubble(row.bubbles[i], labels[i]);
    }
  }
}
