import 'package:flutter/foundation.dart';

import '../models/omr_template.dart';
import '../scorer/omr_score.dart';

T _read<T>(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is T) return value;
  throw FormatException('"$key" must be a $T, got ${value.runtimeType}', json);
}

List<String> _strings(Map<String, Object?> json, String key) => [
  for (final item in _read<List<Object?>>(json, key))
    if (item is String)
      item
    else
      throw FormatException('"$key" must only contain text', json),
];

/// Asks for new multiple-choice questions.
@immutable
class OmrAiQuestionRequest {
  /// Creates a request. Throws a [RangeError] when [count] or [options] is
  /// more than an answer sheet supports.
  OmrAiQuestionRequest({
    required this.topic,
    required this.count,
    this.options = 4,
    this.level,
    this.language = 'English',
  }) {
    RangeError.checkValueInInterval(
      count,
      1,
      OmrTemplate.maxQuestions,
      'count',
    );
    RangeError.checkValueInInterval(
      options,
      OmrTemplate.minOptions,
      OmrTemplate.maxOptions,
      'options',
    );
  }

  /// What the questions are about.
  final String topic;

  /// Number of questions.
  final int count;

  /// Number of options per question.
  final int options;

  /// Difficulty or school grade in your own words, for example `Grade 8`.
  final String? level;

  /// Language of the questions.
  final String language;

  /// Converts this request to JSON-compatible data for your backend.
  Map<String, Object?> toJson() => {
    'topic': topic,
    'count': count,
    'options': options,
    if (level != null) 'level': level,
    'language': language,
  };
}

/// A multiple-choice question written by an AI model.
///
/// It is a draft. A teacher has to check the wording and the answer.
@immutable
class OmrAiQuestion {
  /// Creates a question.
  const OmrAiQuestion({
    required this.text,
    required this.options,
    this.suggestedOption,
    this.topic,
    this.explanation,
  });

  /// Reads a question from the JSON of your backend.
  ///
  /// Throws a [FormatException] when a field is missing or has the wrong type.
  factory OmrAiQuestion.fromJson(Map<String, Object?> json) => OmrAiQuestion(
    text: _read<String>(json, 'text'),
    options: List.unmodifiable(_strings(json, 'options')),
    suggestedOption: _read<int?>(json, 'suggestedOption'),
    topic: _read<String?>(json, 'topic'),
    explanation: _read<String?>(json, 'explanation'),
  );

  /// The question.
  final String text;

  /// The answers to choose from, in the order A, B, C and so on.
  final List<String> options;

  /// Zero-based index of the option the model considers correct. Models make
  /// mistakes, so this is never used for scoring by itself.
  final int? suggestedOption;

  /// Topic of the question.
  final String? topic;

  /// Why the suggested option should be correct.
  final String? explanation;

  /// Converts this question to JSON-compatible data.
  Map<String, Object?> toJson() => {
    'text': text,
    'options': options,
    if (suggestedOption != null) 'suggestedOption': suggestedOption,
    if (topic != null) 'topic': topic,
    if (explanation != null) 'explanation': explanation,
  };
}

/// The answer an AI model suggests for one question.
@immutable
class OmrAiAnswerSuggestion {
  /// Creates a suggestion.
  const OmrAiAnswerSuggestion({
    required this.question,
    required this.option,
    this.reason,
  });

  /// Reads a suggestion from the JSON of your backend.
  ///
  /// Throws a [FormatException] when a field is missing or has the wrong type.
  factory OmrAiAnswerSuggestion.fromJson(Map<String, Object?> json) =>
      OmrAiAnswerSuggestion(
        question: _read<int>(json, 'question'),
        option: _read<int>(json, 'option'),
        reason: _read<String?>(json, 'reason'),
      );

  /// Question number, starting at 1.
  final int question;

  /// Zero-based index of the suggested option.
  final int option;

  /// Why the model suggests it, to help the teacher check.
  final String? reason;

  /// Converts this suggestion to JSON-compatible data.
  Map<String, Object?> toJson() => {
    'question': question,
    'option': option,
    if (reason != null) 'reason': reason,
  };
}

/// What an AI model is told about a scored sheet.
///
/// It holds the finished score. It deliberately has no roll number, set, test
/// ID or image, so no personal data leaves the device with it, and the model
/// has nothing to read bubbles from.
@immutable
class OmrAiResultSummary {
  /// Takes the outcomes from [score]. [topics] maps question numbers to topic
  /// names, so that the analysis can name weak topics.
  OmrAiResultSummary(OmrScore score, {Map<int, String> topics = const {}})
    : total = score.total,
      maximum = score.maximum,
      isProvisional = score.isProvisional,
      outcomes = List.unmodifiable(score.questions.map((q) => q.outcome)),
      topics = Map.unmodifiable(topics);

  /// Marks calculated by the scorer.
  final num total;

  /// Highest possible marks.
  final num maximum;

  /// Whether the score can still change.
  final bool isProvisional;

  /// Outcome of every question, in question order.
  final List<OmrOutcome> outcomes;

  /// Topic names by question number.
  final Map<int, String> topics;

  /// Converts this summary to JSON-compatible data for your backend.
  Map<String, Object?> toJson() => {
    'total': total,
    'maximum': maximum,
    'isProvisional': isProvisional,
    'questions': [
      for (var i = 0; i < outcomes.length; i++)
        {
          'question': i + 1,
          'outcome': outcomes[i].name,
          if (topics[i + 1] != null) 'topic': topics[i + 1],
        },
    ],
  };
}

/// Feedback written by an AI model about a scored sheet.
@immutable
class OmrAiAnalysis {
  /// Creates an analysis.
  const OmrAiAnalysis({
    required this.summary,
    this.weakTopics = const [],
    this.recommendations = const [],
    this.questionsToRevisit = const [],
  });

  /// Reads an analysis from the JSON of your backend.
  ///
  /// Throws a [FormatException] when a field is missing or has the wrong type.
  factory OmrAiAnalysis.fromJson(Map<String, Object?> json) => OmrAiAnalysis(
    summary: _read<String>(json, 'summary'),
    weakTopics: List.unmodifiable(_strings(json, 'weakTopics')),
    recommendations: List.unmodifiable(_strings(json, 'recommendations')),
    questionsToRevisit: List.unmodifiable([
      for (final q in _read<List<Object?>>(json, 'questionsToRevisit'))
        if (q is int)
          q
        else
          throw FormatException(
            '"questionsToRevisit" must only contain integers',
            json,
          ),
    ]),
  );

  /// A short text for the student or teacher.
  final String summary;

  /// Topics with many mistakes.
  final List<String> weakTopics;

  /// What to do next.
  final List<String> recommendations;

  /// Numbers of questions worth another look.
  final List<int> questionsToRevisit;

  /// Converts this analysis to JSON-compatible data.
  Map<String, Object?> toJson() => {
    'summary': summary,
    'weakTopics': weakTopics,
    'recommendations': recommendations,
    'questionsToRevisit': questionsToRevisit,
  };
}

/// Asks for a practice test that follows up on an analysis.
@immutable
class OmrAiPracticeRequest {
  /// Creates a request.
  const OmrAiPracticeRequest({required this.questions, required this.analysis});

  /// Number, options, level and language of the questions.
  final OmrAiQuestionRequest questions;

  /// The analysis whose weak topics should be practiced.
  final OmrAiAnalysis analysis;

  /// Converts this request to JSON-compatible data for your backend.
  Map<String, Object?> toJson() => {
    'questions': questions.toJson(),
    'analysis': analysis.toJson(),
  };
}
