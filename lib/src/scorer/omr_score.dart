import 'package:flutter/foundation.dart';

/// What to do when a student filled more than one bubble of a question.
enum OmrMultipleAnswerPolicy {
  /// The question is wrong and gets the negative marks. This is the usual
  /// exam rule.
  wrong,

  /// The question counts as if it had been left blank.
  ignore,

  /// The question needs review and makes the score provisional. Once a person
  /// has confirmed the double mark, it counts as wrong.
  review,

  /// For questions with several correct options: correct when exactly the
  /// options of the answer key are filled, otherwise wrong.
  exactMatch,
}

/// How a question was scored.
enum OmrOutcome {
  /// The answer matches the key.
  correct,

  /// The answer does not match the key.
  wrong,

  /// No bubble is filled.
  blank,

  /// The answer is not known yet, so it has no marks until a person decides.
  needsReview,
}

/// Why a score is not final.
enum OmrProvisionalReason {
  /// At least one answer needs review.
  unclearAnswers,

  /// The set is blank, unclear or filled more than once, so the right answer
  /// key is not known.
  setNotReadable,

  /// The sheet belongs to a set without an answer key.
  noKeyForSet,

  /// Not all pages were scanned.
  missingPages,

  /// The QR code was not readable, so it is not certain that the sheet
  /// belongs to this test.
  templateNotVerified,
}

/// The score of one question.
@immutable
class OmrQuestionScore {
  /// Creates the score of a question.
  const OmrQuestionScore({
    required this.question,
    required this.outcome,
    required this.marks,
  });

  /// Question number, starting at 1.
  final int question;

  /// How the question was scored.
  final OmrOutcome outcome;

  /// Marks given, which may be negative.
  final num marks;
}

/// The score of one answer sheet.
@immutable
class OmrScore {
  /// Creates a score. Normally only the scorer does this.
  const OmrScore({
    required this.total,
    required this.maximum,
    required this.setCode,
    required this.questions,
    required this.provisionalReasons,
  });

  /// Sum of all marks. Questions that need review add nothing.
  final num total;

  /// Marks for a sheet with every question correct.
  final num maximum;

  /// The set whose answer key was used, or null when there was none.
  final String? setCode;

  /// The score of every question of the template, in order.
  final List<OmrQuestionScore> questions;

  /// Why the score is not final. Empty for a final score.
  final Set<OmrProvisionalReason> provisionalReasons;

  /// Whether the score can still change after a person reviewed the sheet.
  bool get isProvisional => provisionalReasons.isNotEmpty;

  /// Number of correct questions.
  int get correctCount => _count(OmrOutcome.correct);

  /// Number of wrong questions.
  int get wrongCount => _count(OmrOutcome.wrong);

  /// Number of blank questions.
  int get blankCount => _count(OmrOutcome.blank);

  /// Number of questions a person has to decide.
  int get needsReviewCount => _count(OmrOutcome.needsReview);

  /// [total] as a percentage of [maximum]. Negative totals stay negative.
  double get percentage => maximum == 0 ? 0 : total * 100 / maximum;

  /// The outcome of [question], which starts at 1.
  OmrOutcome outcomeOf(int question) => questions[question - 1].outcome;

  int _count(OmrOutcome outcome) =>
      questions.where((q) => q.outcome == outcome).length;

  @override
  String toString() =>
      'OmrScore($total/$maximum${isProvisional ? ' provisional' : ''}, '
      'correct: $correctCount, wrong: $wrongCount, blank: $blankCount, '
      'review: $needsReviewCount)';
}
