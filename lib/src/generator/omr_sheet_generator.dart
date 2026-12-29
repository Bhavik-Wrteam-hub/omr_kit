import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdf/pdf.dart';

import '../layout/sheet_layout.dart';
import '../models/omr_template.dart';
import 'sheet_code.dart';
import 'sheet_drawing.dart';

/// Creates printable answer sheets.
abstract final class OmrSheetGenerator {
  /// Creates an A4 PDF of the answer sheet for [template].
  ///
  /// [title] is printed at the top and shortened when it is too long.
  /// [testId] is printed and stored in the QR code, so the scanner can return
  /// it. It may be up to 32 bytes long.
  ///
  /// The PDF has more than one page when the bubbles would otherwise be too
  /// small to scan, see [OmrTemplate.pageCount].
  ///
  /// [title] and [testId] may use any script that the device can show. Text
  /// outside of Western European is drawn by Flutter and placed as a picture,
  /// which needs the main isolate.
  ///
  /// Print at 100% or "fit to page". The scanner corrects uniform scaling.
  ///
  /// Throws an [ArgumentError] when [testId] is empty or too long.
  static Future<Uint8List> generate(
    OmrTemplate template, {
    required String title,
    required String testId,
  }) async {
    SheetCode.validateTestId(testId);
    final document = PdfDocument();
    PdfInfo(document, title: title, creator: 'omr_kit');
    final line = title.trim().replaceAll(RegExp(r'\s+'), ' ');
    final fonts = _Fonts(document);

    for (final layout in SheetLayout.of(template).pages) {
      final page = PdfPage(
        document,
        pageFormat: const PdfPageFormat(
          SheetMetrics.pageWidth * PdfPageFormat.mm,
          SheetMetrics.pageHeight * PdfPageFormat.mm,
        ),
      );
      final writer = _PageWriter(document, page.getGraphics(), fonts);
      final ops = drawSheetPage(template, layout, title: line, testId: testId);
      for (final op in ops) {
        if (op is TextOp && !fonts.canPrint(op)) {
          await writer.drawTextAsPicture(op);
        } else {
          writer.draw(op);
        }
      }
    }
    return document.save();
  }
}

class _Fonts {
  _Fonts(PdfDocument document)
    : regular = PdfFont.helvetica(document),
      bold = PdfFont.helveticaBold(document);

  final PdfFont regular;
  final PdfFont bold;

  PdfFont fontFor(TextOp op) => op.bold ? bold : regular;

  bool canPrint(TextOp op) => op.text.runes.every(fontFor(op).isRuneSupported);
}

class _PageWriter {
  _PageWriter(this.document, this.graphics, this.fonts);

  static const double _mm = PdfPageFormat.mm;

  /// Texts are never printed smaller than this part of their size.
  static const double _smallest = 0.6;

  final PdfDocument document;
  final PdfGraphics graphics;
  final _Fonts fonts;

  double _x(double mm) => mm * _mm;
  double _y(double mm) => (SheetMetrics.pageHeight - mm) * _mm;

  void draw(DrawOp op) {
    final color = PdfColor(op.gray, op.gray, op.gray);
    graphics
      ..setFillColor(color)
      ..setStrokeColor(color);
    switch (op) {
      case FillRectOp():
        graphics
          ..drawRect(
            _x(op.x),
            _y(op.y + op.height),
            op.width * _mm,
            op.height * _mm,
          )
          ..fillPath();
      case StrokeRectOp():
        graphics
          ..setLineWidth(op.line * _mm)
          ..drawRect(
            _x(op.x),
            _y(op.y + op.height),
            op.width * _mm,
            op.height * _mm,
          )
          ..strokePath();
      case CircleOp():
        final line = op.line;
        if (line != null) graphics.setLineWidth(line * _mm);
        graphics.drawEllipse(
          _x(op.x),
          _y(op.y),
          op.radius * _mm,
          op.radius * _mm,
        );
        line == null ? graphics.fillPath() : graphics.strokePath();
      case LineOp():
        graphics
          ..setLineWidth(op.line * _mm)
          ..drawLine(_x(op.x1), _y(op.y1), _x(op.x2), _y(op.y2))
          ..strokePath();
      case TextOp():
        _text(op);
    }
  }

  void _text(TextOp op) {
    if (op.text.isEmpty) return;
    final font = fonts.fontFor(op);
    var text = op.text;
    var size = op.size;
    double width() => font.stringMetrics(text).advanceWidth * size;
    final limit = op.maxWidth;
    if (limit != null && width() > limit * _mm) {
      size = (size * limit * _mm / width()).clamp(op.size * _smallest, op.size);
      final runes = op.text.runes.toList();
      while (runes.length > 1 && width() > limit * _mm) {
        runes.removeLast();
        text = '${String.fromCharCodes(runes).trimRight()}...';
      }
    }
    final x = switch (op.anchor) {
      TextAnchor.left => _x(op.x),
      TextAnchor.center => _x(op.x) - width() / 2,
      TextAnchor.right => _x(op.x) - width(),
    };
    graphics.drawString(font, size, text, x, _y(op.y));
  }

  /// Draws text that the built-in fonts cannot print.
  ///
  /// The PDF library places one glyph after another. Hindi, Arabic and many
  /// other scripts need glyphs to be joined and reordered, which the text
  /// engine of Flutter does.
  Future<void> drawTextAsPicture(TextOp op) async {
    const pixelsPerPoint = 5.0;
    const padding = 4.0;
    final limit = op.maxWidth == null
        ? double.infinity
        : op.maxWidth! * _mm * pixelsPerPoint;
    var paragraph = _paragraph(op, op.size * pixelsPerPoint);
    if (paragraph.maxIntrinsicWidth > limit) {
      final fit = math.max(limit / paragraph.maxIntrinsicWidth, _smallest);
      paragraph.dispose();
      paragraph = _paragraph(op, op.size * pixelsPerPoint * fit);
    }
    // One more pixel, or rounding could cut off a text that just fits.
    final textWidth = math.min(paragraph.maxIntrinsicWidth.ceil() + 1.0, limit);
    paragraph.layout(ui.ParagraphConstraints(width: textWidth));

    final width = (textWidth + 2 * padding).ceil();
    final height = (paragraph.height + 2 * padding).ceil();
    final recorder = ui.PictureRecorder();
    ui.Canvas(
      recorder,
    ).drawParagraph(paragraph, const ui.Offset(padding, padding));
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final pixels = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final baseline = padding + paragraph.alphabeticBaseline;
    image.dispose();
    picture.dispose();
    paragraph.dispose();

    final left = switch (op.anchor) {
      TextAnchor.left => _x(op.x),
      TextAnchor.center => _x(op.x) - textWidth / 2 / pixelsPerPoint,
      TextAnchor.right => _x(op.x) - textWidth / pixelsPerPoint,
    };
    graphics.drawImage(
      PdfImage(
        document,
        image: pixels!.buffer.asUint8List(),
        width: width,
        height: height,
      ),
      left - padding / pixelsPerPoint,
      _y(op.y) - (height - baseline) / pixelsPerPoint,
      width / pixelsPerPoint,
      height / pixelsPerPoint,
    );
  }

  static final RegExp _startsRightToLeft = RegExp(
    r'^[^\p{L}]*[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]',
    unicode: true,
  );

  static ui.Paragraph _paragraph(TextOp op, double size) {
    final gray = (op.gray * 255).round();
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              maxLines: 1,
              ellipsis: '...',
              textAlign: ui.TextAlign.left,
              textDirection: _startsRightToLeft.hasMatch(op.text)
                  ? ui.TextDirection.rtl
                  : ui.TextDirection.ltr,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: ui.Color.fromARGB(255, gray, gray, gray),
              fontSize: size,
              fontWeight: op.bold ? ui.FontWeight.bold : null,
            ),
          )
          ..addText(op.text);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
  }
}
