import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';
import 'package:omr_kit/src/layout/sheet_layout.dart';

void main() {
  test('every supported template fits the page without overlaps', () {
    var templates = 0;
    for (var options = 2; options <= 5; options++) {
      for (final (roll, sets) in [(0, 1), (6, 4), (12, 8), (0, 8), (12, 1)]) {
        for (var questions = 1; questions <= 200; questions++) {
          final t = OmrTemplate.standard(
            questions: questions,
            options: options,
            rollDigits: roll,
            sets: sets,
          );
          _check(t);
          templates++;
        }
      }
    }
    expect(templates, 4 * 5 * 200);
  });

  test('uses more pages instead of tiny bubbles', () {
    final small = OmrTemplate.standard(questions: 50, sets: 4);
    final large = OmrTemplate.standard(questions: 200, options: 5, sets: 4);
    expect(small.pageCount, 1);
    expect(large.pageCount, greaterThan(1));
    expect(SheetLayout.of(small).diameter, SheetMetrics.maxDiameter);
  });
}

void _check(OmrTemplate t) {
  final layout = SheetLayout.of(t);
  expect(
    layout.diameter,
    greaterThanOrEqualTo(SheetMetrics.minDiameter - 1e-9),
    reason: '$t',
  );
  final seen = <int>[];
  for (final page in layout.pages) {
    expect(page.questions, isNotEmpty, reason: '$t');
    seen.addAll(page.questions.map((q) => q.question));
    expect(page.rollDigits.length, t.rollDigits);
    expect(page.sets.length, t.sets == 1 ? 0 : t.sets);

    final spots = [for (final g in page.groups) ...g];
    // Sorting by y keeps the pairwise check fast.
    spots.sort((a, b) => a.y.compareTo(b.y));
    for (var i = 0; i < spots.length; i++) {
      final a = spots[i];
      final inside =
          a.x - a.radius >= SheetMetrics.contentLeft - 1e-6 &&
          a.x + a.radius <= SheetMetrics.contentRight + 1e-6 &&
          a.y - a.radius >= SheetMetrics.bodyTop - 1e-6 &&
          a.y + a.radius <= SheetMetrics.bodyBottom + 1e-6;
      if (!inside) fail('$t page ${page.page}: bubble at ${a.x}, ${a.y}');
      for (var j = i + 1; j < spots.length && spots[j].y - a.y < 7; j++) {
        final b = spots[j];
        final gap =
            math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2)) -
            a.radius -
            b.radius;
        if (gap < 1) fail('$t: gap $gap mm at ${a.x}, ${a.y}');
      }
    }
  }
  expect(seen, [for (var q = 1; q <= t.questions; q++) q], reason: '$t');
}
