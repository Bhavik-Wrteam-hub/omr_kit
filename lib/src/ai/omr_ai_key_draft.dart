import 'package:flutter/foundation.dart';

import '../models/omr_answer_key.dart';
import '../models/omr_template.dart';
import 'omr_ai_models.dart';

/// An answer key suggested by an AI model, waiting for a teacher.
///
/// The scorer does not accept a draft. It only becomes an [OmrAnswerKey] after
/// a person approved every question:
///
/// ```dart
/// draft = draft.approve(1);              // The suggestion is right.
/// draft = draft.approve(2, letters: 'C'); // The teacher knows better.
/// if (draft.isApproved) key = draft.toAnswerKey();
/// ```
@immutable
class OmrAiKeyDraft {
  /// Creates a draft in which nothing is approved yet.
  ///
  /// Throws an [ArgumentError] unless [suggestions] covers the questions 1, 2,
  /// 3 and so on without gaps.
  factory OmrAiKeyDraft(List<OmrAiAnswerSuggestion> suggestions) {
    final sorted = [...suggestions]
      ..sort((a, b) => a.question.compareTo(b.question));
    for (var i = 0; i < sorted.length; i++) {
      if (sorted[i].question != i + 1) {
        throw ArgumentError.value(
          suggestions,
          'suggestions',
          'must have exactly one entry for question ${i + 1}',
        );
      }
    }
    return OmrAiKeyDraft._(List.unmodifiable(sorted), const {});
  }

  const OmrAiKeyDraft._(this.suggestions, this._approved);

  /// What the model suggested, in question order.
  final List<OmrAiAnswerSuggestion> suggestions;

  final Map<int, String> _approved;

  /// Whether a person approved [question].
  bool isQuestionApproved(int question) => _approved.containsKey(question);

  /// Whether a person approved every question.
  bool get isApproved =>
      suggestions.isNotEmpty && _approved.length == suggestions.length;

  /// Questions that still need approval.
  List<int> get openQuestions => [
    for (final s in suggestions)
      if (!isQuestionApproved(s.question)) s.question,
  ];

  /// The approved letters of [question], or the suggested one before that.
  String lettersFor(int question) =>
      _approved[question] ??
      OmrTemplate.letterFor(suggestions[question - 1].option);

  /// Returns a copy in which a teacher approved [question].
  ///
  /// Pass [letters] to replace the suggestion. Throws a [RangeError] for an
  /// unknown question and a [FormatException] for invalid letters.
  OmrAiKeyDraft approve(int question, {String? letters}) {
    RangeError.checkValueInInterval(
      question,
      1,
      suggestions.length,
      'question',
    );
    final answer = OmrAnswerKey([letters ?? lettersFor(question)]);
    return OmrAiKeyDraft._(
      suggestions,
      Map.unmodifiable({..._approved, question: answer.lettersFor(1)}),
    );
  }

  /// The approved answer key.
  ///
  /// Throws a [StateError] while [openQuestions] is not empty.
  OmrAnswerKey toAnswerKey() {
    if (!isApproved) {
      throw StateError(
        'A teacher has not approved these questions yet: $openQuestions',
      );
    }
    return OmrAnswerKey([for (final s in suggestions) _approved[s.question]!]);
  }
}
