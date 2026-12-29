import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';

import 'support/fake_result.dart';

void main() {
  final five = OmrTemplate.standard(questions: 5, sets: 4);
  final key = OmrAnswerKey.fromString('ABCDA');

  test('+4/-1 with 70 correct and 20 wrong is 260', () {
    final template = OmrTemplate.standard(questions: 100);
    final result = fakeResult(template, [
      for (var i = 0; i < 70; i++) 'A',
      for (var i = 0; i < 20; i++) 'B',
      for (var i = 0; i < 10; i++) '',
    ]);
    final score = OmrScorer.score(
      result,
      answerKeys: {'A': OmrAnswerKey.fromString('A' * 100)},
      correct: 4,
      wrong: -1,
    );
    expect(score.total, 260);
    expect(score.maximum, 400);
    expect(score.percentage, 65);
    expect(score.correctCount, 70);
    expect(score.wrongCount, 20);
    expect(score.blankCount, 10);
    expect(score.needsReviewCount, 0);
    expect(score.isProvisional, isFalse);
  });

  test('unclear answers get no marks and make the score provisional', () {
    final result = fakeResult(five, ['A', '?', 'C', 'A', '']);
    OmrScore score(OmrResult r) =>
        OmrScorer.score(r, answerKeys: {'A': key}, correct: 4, wrong: -1);

    final before = score(result);
    expect(before.total, 7);
    expect(before.needsReviewCount, 1);
    expect(before.provisionalReasons, {OmrProvisionalReason.unclearAnswers});
    expect(before.outcomeOf(2), OmrOutcome.needsReview);

    final after = score(result.withAnswer(2, [1]));
    expect(after.total, 11);
    expect(after.isProvisional, isFalse);
    expect(result.answerFor(2)!.needsReview, isTrue, reason: 'unchanged');
  });

  test('uses the key of the scanned set', () {
    final keys = {'A': key, 'C': OmrAnswerKey.fromString('BBBBB')};
    final answers = ['B', 'B', 'B', 'B', 'B'];
    OmrScore score(String set) =>
        OmrScorer.score(fakeResult(five, answers, set: set), answerKeys: keys);

    expect(score('C').total, 5);
    expect(score('A').total, 1);

    final noKey = score('D');
    expect(noKey.total, 0);
    expect(noKey.needsReviewCount, 5);
    expect(noKey.provisionalReasons, {OmrProvisionalReason.noKeyForSet});

    for (final set in ['', '?', 'AC']) {
      final unknown = score(set);
      expect(unknown.setCode, isNull);
      expect(unknown.provisionalReasons, {OmrProvisionalReason.setNotReadable});
    }
    final fixed = fakeResult(five, answers, set: '?').withSet('C');
    expect(OmrScorer.score(fixed, answerKeys: keys).total, 5);
  });

  test('multiple-answer policies', () {
    final result = fakeResult(five, ['AB', 'B', 'C', 'D', 'A']);
    OmrScore score(OmrResult r, OmrMultipleAnswerPolicy policy) =>
        OmrScorer.score(
          r,
          answerKeys: {'A': key},
          correct: 4,
          wrong: -1,
          multipleAnswerPolicy: policy,
        );
    expect(score(result, OmrMultipleAnswerPolicy.wrong).total, 15);
    final ignored = score(result, OmrMultipleAnswerPolicy.ignore);
    expect((ignored.total, ignored.blankCount), (16, 1));
    final review = score(result, OmrMultipleAnswerPolicy.review);
    expect((review.total, review.isProvisional), (16, true));
    final confirmed = score(
      result.withAnswer(1, [0, 1]),
      OmrMultipleAnswerPolicy.review,
    );
    expect((confirmed.total, confirmed.isProvisional), (15, false));
  });

  test('questions with several correct options', () {
    final template = OmrTemplate.standard(questions: 3);
    final several = OmrAnswerKey(['AC', 'AC', 'AC']);
    final result = fakeResult(template, ['A', 'AC', 'B']);
    List<OmrOutcome> outcomes(OmrMultipleAnswerPolicy policy) => [
      for (final q in OmrScorer.score(
        result,
        answerKeys: {'A': several},
        multipleAnswerPolicy: policy,
      ).questions)
        q.outcome,
    ];
    expect(outcomes(OmrMultipleAnswerPolicy.wrong), [
      OmrOutcome.correct,
      OmrOutcome.wrong,
      OmrOutcome.wrong,
    ]);
    expect(outcomes(OmrMultipleAnswerPolicy.exactMatch), [
      OmrOutcome.wrong,
      OmrOutcome.correct,
      OmrOutcome.wrong,
    ]);
  });

  test('a missing page or an unverified sheet is provisional', () {
    final template = OmrTemplate.standard(questions: 200, options: 5);
    final onePage = fakeResult(template, List.filled(200, 'A'));
    final score = OmrScorer.score(
      onePage,
      answerKeys: {'A': OmrAnswerKey.fromString('A' * 200)},
    );
    expect(score.provisionalReasons, {OmrProvisionalReason.missingPages});
    expect(score.correctCount + score.needsReviewCount, 200);
    expect(score.correctCount, onePage.answers.length);

    final unverified = fakeResult(five, List.filled(5, 'A'), verified: false);
    OmrScore scoreFive(OmrResult r) =>
        OmrScorer.score(r, answerKeys: {'A': key});
    expect(scoreFive(unverified).provisionalReasons, {
      OmrProvisionalReason.templateNotVerified,
    });
    expect(scoreFive(unverified.withTestId('T1')).isProvisional, isFalse);
  });

  test('fractional marks do not collect rounding errors', () {
    final template = OmrTemplate.standard(questions: 30);
    final score = OmrScorer.score(
      fakeResult(template, List.filled(30, 'B')),
      answerKeys: {'A': OmrAnswerKey.fromString('A' * 30)},
      wrong: -0.1,
    );
    expect(score.total, -3);
  });

  test('rejects keys and marks that make no sense', () {
    final result = fakeResult(five, List.filled(5, 'A'));
    void rejects(
      Map<String, OmrAnswerKey> keys, {
      num correct = 1,
      num wrong = 0,
    }) => expect(
      () => OmrScorer.score(
        result,
        answerKeys: keys,
        correct: correct,
        wrong: wrong,
      ),
      throwsArgumentError,
    );
    rejects({});
    rejects({'E': key});
    rejects({'A': OmrAnswerKey.fromString('ABCD')});
    rejects({'A': OmrAnswerKey.fromString('ABCDE')});
    rejects({'A': key}, wrong: 1);
    rejects({'A': key}, correct: 0);
    rejects({'A': key}, correct: double.nan);
  });

  test('corrections are validated', () {
    final result = fakeResult(five, List.filled(5, 'A'), roll: '12?456');
    expect(result.rollNumber, isNull);
    expect(result.withRollNumber('123456').rollNumber, '123456');
    expect(() => result.withRollNumber('12345'), throwsArgumentError);
    expect(() => result.withRollNumber('12345x'), throwsArgumentError);
    expect(() => result.withSet('Z'), throwsArgumentError);
    expect(() => result.withAnswer(6, [0]), throwsArgumentError);
    expect(() => result.withAnswer(1, [4]), throwsRangeError);
  });

  test('pages that disagree about the student become unclear', () {
    final template = OmrTemplate.standard(questions: 200, options: 5, sets: 2);
    final all = List.filled(200, 'A');
    final merged = OmrResult.merge([
      fakeResult(template, all, page: 2, roll: '123456', set: 'B'),
      fakeResult(template, all, roll: '123457', set: 'B'),
    ]);
    expect(merged.rollNumber, isNull);
    expect(merged.rollDigits.last.status, OmrAnswerStatus.unclear);
    expect(merged.rollDigits.first.text, '1');
    expect(merged.setCode, 'B');
    expect(merged.answers.map((a) => a.question), [
      for (var q = 1; q <= 200; q++) q,
    ]);
  });
}
