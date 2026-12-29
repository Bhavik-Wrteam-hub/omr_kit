import '../models/omr_answer_key.dart';
import '../models/omr_result.dart';
import '../models/omr_template.dart';
import 'omr_score.dart';

/// Scores scanned answer sheets with plain arithmetic.
abstract final class OmrScorer {
  /// Scores [result] with the answer key of its set.
  ///
  /// * [answerKeys] maps set letters to keys. A template with a single set
  ///   uses `A`. Every key must cover all questions of the template.
  /// * [correct], [wrong] and [blank] are the marks per question. Give
  ///   negative marking as a negative number, for example `wrong: -1`.
  /// * [multipleAnswerPolicy] decides about double marks. If the key lists
  ///   several options for a question, one filled bubble is correct when it is
  ///   any of them, except with [OmrMultipleAnswerPolicy.exactMatch].
  ///
  /// The score is provisional when anything is left for a person to decide,
  /// see [OmrScore.provisionalReasons]. Such questions get no marks.
  ///
  /// ```dart
  /// final score = OmrScorer.score(result,
  ///   answerKeys: {'A': key}, correct: 4, wrong: -1);
  /// ```
  ///
  /// Throws an [ArgumentError] when a key does not fit the template or the
  /// marks make no sense.
  static OmrScore score(
    OmrResult result, {
    required Map<String, OmrAnswerKey> answerKeys,
    num correct = 1,
    num wrong = 0,
    num blank = 0,
    OmrMultipleAnswerPolicy multipleAnswerPolicy =
        OmrMultipleAnswerPolicy.wrong,
  }) {
    final template = result.template;
    _checkKeys(answerKeys, template);
    if (!correct.isFinite || correct <= 0) {
      throw ArgumentError.value(correct, 'correct', 'must be positive');
    }
    if (!wrong.isFinite || wrong > 0) {
      throw ArgumentError.value(
        wrong,
        'wrong',
        'must be zero or negative, for example -1',
      );
    }
    if (!blank.isFinite) {
      throw ArgumentError.value(blank, 'blank', 'must be a number');
    }

    final setCode = result.setCode;
    final key = answerKeys[setCode];
    final answers = {for (final a in result.answers) a.question: a};
    final outcomes = [
      for (var q = 1; q <= template.questions; q++)
        key == null
            ? OmrOutcome.needsReview
            : _outcome(answers[q], key.correctOptions(q), multipleAnswerPolicy),
    ];
    num marksFor(OmrOutcome outcome) => switch (outcome) {
      OmrOutcome.correct => correct,
      OmrOutcome.wrong => wrong,
      OmrOutcome.blank => blank,
      OmrOutcome.needsReview => 0,
    };
    // Multiplying instead of adding up avoids rounding errors with marks such
    // as 0.1.
    num total = 0;
    for (final outcome in OmrOutcome.values) {
      total += marksFor(outcome) * outcomes.where((o) => o == outcome).length;
    }

    return OmrScore(
      total: total,
      maximum: correct * template.questions,
      setCode: key == null ? null : setCode,
      questions: List.unmodifiable([
        for (var i = 0; i < outcomes.length; i++)
          OmrQuestionScore(
            question: i + 1,
            outcome: outcomes[i],
            marks: marksFor(outcomes[i]),
          ),
      ]),
      provisionalReasons: Set.unmodifiable({
        if (setCode == null) OmrProvisionalReason.setNotReadable,
        if (setCode != null && key == null) OmrProvisionalReason.noKeyForSet,
        if (result.missingPages.isNotEmpty) OmrProvisionalReason.missingPages,
        if (!result.templateVerified) OmrProvisionalReason.templateNotVerified,
        if (key != null &&
            result.answers.any(
              (a) => outcomes[a.question - 1] == OmrOutcome.needsReview,
            ))
          OmrProvisionalReason.unclearAnswers,
      }),
    );
  }

  static OmrOutcome _outcome(
    OmrAnswer? answer,
    Set<int> accepted,
    OmrMultipleAnswerPolicy policy,
  ) {
    if (answer == null || answer.needsReview) return OmrOutcome.needsReview;
    final selected = answer.selected;
    if (selected.isEmpty) return OmrOutcome.blank;
    OmrOutcome when(bool correct) =>
        correct ? OmrOutcome.correct : OmrOutcome.wrong;
    if (policy == OmrMultipleAnswerPolicy.exactMatch) {
      return when(
        selected.length == accepted.length && accepted.containsAll(selected),
      );
    }
    if (selected.length == 1) return when(accepted.contains(selected.single));
    return switch (policy) {
      OmrMultipleAnswerPolicy.ignore => OmrOutcome.blank,
      OmrMultipleAnswerPolicy.review when !answer.reviewed =>
        OmrOutcome.needsReview,
      _ => OmrOutcome.wrong,
    };
  }

  static void _checkKeys(Map<String, OmrAnswerKey> keys, OmrTemplate template) {
    if (keys.isEmpty) {
      throw ArgumentError.value(keys, 'answerKeys', 'must not be empty');
    }
    for (final MapEntry(key: set, value: key) in keys.entries) {
      if (!template.setLabels.contains(set)) {
        throw ArgumentError.value(
          set,
          'answerKeys',
          'the template only has the sets ${template.setLabels.join(', ')}',
        );
      }
      if (key.length != template.questions) {
        throw ArgumentError.value(
          key.length,
          'answerKeys',
          'the key of set $set must have ${template.questions} answers',
        );
      }
      for (var q = 1; q <= key.length; q++) {
        if (key.correctOptions(q).any((o) => o >= template.options)) {
          throw ArgumentError.value(
            key.lettersFor(q),
            'answerKeys',
            'question $q of set $set has an option that is not on the sheet',
          );
        }
      }
    }
  }
}
