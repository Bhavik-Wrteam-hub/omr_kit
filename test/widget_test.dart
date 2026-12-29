import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';

import 'support/fake_result.dart';

void main() {
  final template = OmrTemplate.standard(questions: 5, rollDigits: 2, sets: 2);
  final key = OmrAnswerKey.fromString('AAAAA');

  testWidgets('overlay colors answers by outcome', (tester) async {
    final result = fakeResult(template, ['A', 'B', '?', '', 'A']);
    final score = OmrScorer.score(result, answerKeys: {'A': key});
    final boundary = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: boundary,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: OmrResultOverlay(result: result, score: score),
          ),
        ),
      ),
    );
    final (pixels, size) = (await tester.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 3);
      final data = await image.toByteData();
      return (data!, Size(image.width.toDouble(), image.height.toDouble()));
    }))!;

    // The ring around a bubble, a little outside of its centre.
    Color ring(int question, int option) {
      final b = result.answerFor(question)!.bubbles[option];
      final x = (b.pagePosition.dx + b.radius * 1.1) * size.width;
      final y = b.pagePosition.dy * size.height;
      return _pixel(pixels, size, x, y);
    }

    const correct = Color(0xFF2E7D32);
    const wrong = Color(0xFFC62828);
    const review = Color(0xFFEF6C00);
    const paper = Color(0xFFFFFFFF);
    expect(ring(1, 0), correct);
    expect(ring(1, 1), paper);
    expect(ring(2, 1), wrong);
    expect(ring(2, 0), paper);
    for (var option = 0; option < 4; option++) {
      expect(ring(3, option), review);
      expect(ring(4, option), paper);
    }
    expect(ring(5, 0), correct);
  });

  testWidgets('overlay describes the score for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    final result = fakeResult(template, ['A', 'B', '?', '', 'A']);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: OmrResultOverlay(
          result: result,
          score: OmrScorer.score(result, answerKeys: {'A': key}),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel(
        'Answer sheet, 2 correct, 1 wrong, 1 blank, 1 to review',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('review widget resolves everything that is open', (tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    var result = fakeResult(
      template,
      ['A', '?', '', 'B', '?'],
      roll: '7?',
      set: '?',
      verified: false,
    );
    OmrScore score() =>
        OmrScorer.score(result, answerKeys: {'A': key, 'B': key});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => OmrReviewWidget(
              result: result,
              onChanged: (r) => setState(() => result = r),
            ),
          ),
        ),
      ),
    );
    expect(score().isProvisional, isTrue);
    expect(find.text('Question 1'), findsNothing);
    expect(find.text('Question 2'), findsOneWidget);
    expect(find.text('Question 5'), findsOneWidget);
    Finder inCard(String key, String text) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.text(text),
    );

    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('test ID')),
        matching: find.byType(TextField),
      ),
      'T9',
    );
    await tester.pump();
    await tester.tap(find.text('Confirm'));
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('roll')),
        matching: find.byType(TextFormField),
      ),
      '78',
    );
    await tester.pump();
    await tester.tap(inCard('set', 'B'));
    await tester.pump();
    await tester.tap(inCard('question 2', 'A'));
    await tester.pump();
    await tester.tap(inCard('question 5', 'Blank'));
    await tester.pump();

    expect(result.testId, 'T9');
    expect(result.rollNumber, '78');
    expect(result.setCode, 'B');
    expect(result.answerFor(2)!.text, 'A');
    expect(result.answerFor(5)!.status, OmrAnswerStatus.blank);
    expect(result.answerFor(5)!.reviewed, isTrue);
    expect(score().isProvisional, isFalse);
    expect(score().total, 2);

    // Decided entries stay, so that a slip can be corrected.
    await tester.tap(inCard('question 2', 'C'));
    await tester.pump();
    expect(result.answerFor(2)!.text, 'AC');
    await tester.tap(inCard('question 2', 'A'));
    await tester.pump();
    expect(result.answerFor(2)!.text, 'C');
  });

  testWidgets('review widget says when nothing is open', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OmrReviewWidget(
            result: fakeResult(template, List.filled(5, 'A')),
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Nothing to review.'), findsOneWidget);
  });
}

Color _pixel(ByteData data, ui.Size size, double x, double y) {
  final i = (y.floor() * size.width.toInt() + x.floor()) * 4;
  return Color.fromARGB(
    data.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
}
