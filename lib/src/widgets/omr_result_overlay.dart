import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../layout/sheet_layout.dart';
import '../models/omr_result.dart';
import '../scorer/omr_score.dart';

/// Shows a scanned page with the result drawn on top of it.
///
/// Correct answers are green, wrong ones red, and everything a person still
/// has to decide is orange. A tick, cross or question mark next to each
/// question says the same without relying on color. Blank questions are not
/// marked.
///
/// ```dart
/// OmrResultOverlay(result: result, score: score)
/// ```
class OmrResultOverlay extends StatelessWidget {
  /// Creates an overlay for one page of [result].
  ///
  /// Shows the straightened page by default. To draw on the original photo
  /// instead, pass the scanned bytes as [photo]. Without any image, the marks
  /// are drawn on white.
  const OmrResultOverlay({
    super.key,
    required this.result,
    this.score,
    this.page,
    this.photo,
    this.correctColor = const Color(0xFF2E7D32),
    this.wrongColor = const Color(0xFFC62828),
    this.reviewColor = const Color(0xFFEF6C00),
    this.neutralColor = const Color(0xFF1565C0),
  });

  /// The scan result to show.
  final OmrResult result;

  /// The score of [result]. Without it, filled bubbles have [neutralColor].
  final OmrScore? score;

  /// Page number to show. Defaults to the first scanned page.
  final int? page;

  /// The bytes that were scanned, to draw on the photo itself.
  final Uint8List? photo;

  /// Color of correct answers.
  final Color correctColor;

  /// Color of wrong answers.
  final Color wrongColor;

  /// Color of readings that need review.
  final Color reviewColor;

  /// Color of filled bubbles that are not scored, such as the roll number.
  final Color neutralColor;

  @override
  Widget build(BuildContext context) {
    final shown = result.pages.firstWhere(
      (p) => page == null || p.page == page,
      orElse: () => throw ArgumentError.value(page, 'page', 'was not scanned'),
    );
    final onPhoto = photo != null;
    final image = photo ?? shown.image;
    return AspectRatio(
      aspectRatio: onPhoto
          ? shown.photoSize.aspectRatio
          : SheetMetrics.pageWidth / SheetMetrics.pageHeight,
      child: Semantics(
        image: true,
        label: _description(),
        child: CustomPaint(
          foregroundPainter: _OverlayPainter(this, shown, onPhoto: onPhoto),
          child: image == null
              ? const ColoredBox(color: Color(0xFFFFFFFF))
              : Image.memory(
                  image,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                ),
        ),
      ),
    );
  }

  String _description() {
    final score = this.score;
    if (score == null) {
      return 'Answer sheet, ${result.unclearAnswers.length} to review';
    }
    return 'Answer sheet, ${score.correctCount} correct, '
        '${score.wrongCount} wrong, ${score.blankCount} blank, '
        '${score.needsReviewCount} to review';
  }
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.widget, this.page, {required this.onPhoto});

  final OmrResultOverlay widget;
  final OmrPage page;
  final bool onPhoto;

  @override
  void paint(Canvas canvas, Size size) {
    final result = widget.result;
    final layout = SheetLayout.of(result.template).pages[page.page - 1];
    final onPage = {for (final row in layout.questions) row.question};

    // The merged roll number and set come from the first scanned page.
    if (page.page == result.pages.first.page) {
      for (final reading in [...result.rollDigits, ?result.setReading]) {
        _drawReading(
          canvas,
          size,
          reading,
          reading.needsReview ? widget.reviewColor : widget.neutralColor,
        );
      }
    }
    for (final answer in result.answers) {
      if (!onPage.contains(answer.question)) continue;
      final outcome = answer.needsReview
          ? OmrOutcome.needsReview
          : widget.score?.outcomeOf(answer.question);
      final color = switch (outcome) {
        OmrOutcome.correct => widget.correctColor,
        OmrOutcome.wrong => widget.wrongColor,
        OmrOutcome.needsReview => widget.reviewColor,
        OmrOutcome.blank => null,
        null => widget.neutralColor,
      };
      if (color == null) continue;
      _drawReading(
        canvas,
        size,
        answer,
        color,
        all: outcome == OmrOutcome.needsReview,
      );
      if (outcome != null) _drawSymbol(canvas, size, answer, outcome, color);
    }
  }

  Offset _center(OmrBubble b, Size size) => onPhoto
      ? Offset(
          b.imagePosition.dx * size.width / page.photoSize.width,
          b.imagePosition.dy * size.height / page.photoSize.height,
        )
      : Offset(b.pagePosition.dx * size.width, b.pagePosition.dy * size.height);

  /// Radius on screen. In a photo it follows from the bubble spacing, since
  /// the sheet may be small or tilted there.
  double _radius(OmrReading reading, Size size) {
    final bubbles = reading.bubbles;
    final radius = bubbles.first.radius;
    if (!onPhoto || bubbles.length < 2) return radius * size.width;
    final a = bubbles.first;
    final b = bubbles.last;
    final onSheet = Offset(
      (b.pagePosition.dx - a.pagePosition.dx) * SheetMetrics.pageWidth,
      (b.pagePosition.dy - a.pagePosition.dy) * SheetMetrics.pageHeight,
    ).distance;
    final onScreen = (_center(b, size) - _center(a, size)).distance;
    return radius * SheetMetrics.pageWidth * onScreen / onSheet;
  }

  void _drawReading(
    Canvas canvas,
    Size size,
    OmrReading reading,
    Color color, {
    bool all = false,
  }) {
    final radius = _radius(reading, size);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, radius * 0.3);
    final fill = Paint()..color = color.withValues(alpha: 0.3);
    final marked = {
      ...reading.selected,
      if (all || reading.needsReview)
        for (var i = 0; i < reading.bubbles.length; i++) i,
    };
    for (final i in marked) {
      final center = _center(reading.bubbles[i], size);
      if (!all && !reading.needsReview) {
        canvas.drawCircle(center, radius, fill);
      }
      canvas.drawCircle(center, radius * 1.1, line);
    }
  }

  void _drawSymbol(
    Canvas canvas,
    Size size,
    OmrReading reading,
    OmrOutcome outcome,
    Color color,
  ) {
    final bubbles = reading.bubbles;
    final last = _center(bubbles.last, size);
    final step = last - _center(bubbles[bubbles.length - 2], size);
    final c = last + step * 0.95;
    final r = _radius(reading, size) * 0.75;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.5, r * 0.45);
    switch (outcome) {
      case OmrOutcome.correct:
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - r, c.dy)
            ..lineTo(c.dx - r * 0.3, c.dy + r * 0.7)
            ..lineTo(c.dx + r, c.dy - r * 0.8),
          paint,
        );
      case OmrOutcome.wrong:
        canvas
          ..drawLine(c + Offset(-r, -r) * 0.75, c + Offset(r, r) * 0.75, paint)
          ..drawLine(c + Offset(r, -r) * 0.75, c + Offset(-r, r) * 0.75, paint);
      case OmrOutcome.needsReview:
        final text = TextPainter(
          text: TextSpan(
            text: '?',
            style: TextStyle(
              color: color,
              fontSize: r * 3,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas, c - Offset(text.width / 2, text.height / 2));
        text.dispose();
      case OmrOutcome.blank:
        break;
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.widget.result != widget.result ||
      old.widget.score != widget.score ||
      old.page != page ||
      old.onPhoto != onPhoto ||
      old.widget.correctColor != widget.correctColor ||
      old.widget.wrongColor != widget.wrongColor ||
      old.widget.reviewColor != widget.reviewColor ||
      old.widget.neutralColor != widget.neutralColor;
}
