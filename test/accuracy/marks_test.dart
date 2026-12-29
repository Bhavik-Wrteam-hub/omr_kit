import 'package:flutter_test/flutter_test.dart';

import '../support/accuracy_run.dart';
import '../support/synthetic_sheet.dart';

FilledSheet _blankSome(FilledSheet sheet) => sheet.withAnswers({
  for (var q = 1; q <= sheet.template.questions; q += 3) q: const {},
});

FilledSheet _allBlank(FilledSheet sheet) =>
    FilledSheet(sheet.template, answers: const {}, set: '');

FilledSheet _doubleSome(FilledSheet sheet) => sheet.withAnswers({
  for (var q = 1; q <= sheet.template.questions; q += 4)
    q: {q % sheet.template.options, (q + 1) % sheet.template.options},
});

void main() {
  test('blank, double-marked and pencil sheets', () async {
    await expectAccurate(const [
      Condition('some blank', Shot(), change: _blankSome),
      Condition('all blank', Shot(), change: _allBlank),
      Condition(
        'all blank, shadow',
        Shot(shadow: true, hardShadow: true),
        change: _allBlank,
      ),
      Condition('double-marked', Shot(), change: _doubleSome),
      Condition(
        'double-marked, tilted',
        Shot(tilt: (0.2, 0.15), shadow: true),
        change: _doubleSome,
      ),
      Condition('pencil', Shot(), pen: Pen.pencil),
      Condition('light pencil', Shot(shadow: true), pen: Pen.lightPencil),
    ]);
  });
}
