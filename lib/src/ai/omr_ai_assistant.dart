import '../models/omr_template.dart';
import '../scorer/omr_score.dart';
import 'omr_ai_key_draft.dart';
import 'omr_ai_models.dart';
import 'omr_ai_provider.dart';

/// Thrown when an AI model returned something that cannot be used.
class OmrAiException implements Exception {
  /// Creates an exception with everything that is wrong.
  const OmrAiException(this.problems);

  /// English descriptions of the problems, for logs and debugging.
  final List<String> problems;

  @override
  String toString() => 'OmrAiException: ${problems.join(' ')}';
}

/// Uses an [OmrAiProvider] and checks everything it returns.
///
/// Models leave out options, repeat questions or refer to questions that do
/// not exist. Such output is rejected with an [OmrAiException] instead of
/// reaching a test. Errors of the provider itself are passed on unchanged.
///
/// The checks cover the form, not the facts. A teacher still has to read the
/// questions and approve the answers, see [OmrAiKeyDraft].
class OmrAiAssistant {
  /// Creates an assistant that uses [provider].
  const OmrAiAssistant(this.provider);

  /// The connection to your backend.
  final OmrAiProvider provider;

  /// Writes new questions for a teacher to check.
  Future<List<OmrAiQuestion>> generateQuestions(
    OmrAiQuestionRequest request,
  ) async =>
      _checkQuestions(await provider.generateQuestions(request), request);

  /// Suggests an answer key for a teacher to approve.
  Future<OmrAiKeyDraft> suggestAnswerKey(List<OmrAiQuestion> questions) async {
    if (questions.isEmpty) {
      throw ArgumentError.value(questions, 'questions', 'must not be empty');
    }
    final suggestions = await provider.suggestAnswerKey(questions);
    final problems = <String>[];
    final seen = <int>{};
    for (final s in suggestions) {
      if (s.question < 1 || s.question > questions.length) {
        problems.add('There is no question ${s.question}.');
      } else if (!seen.add(s.question)) {
        problems.add('Question ${s.question} has two answers.');
      } else if (s.option < 0 ||
          s.option >= questions[s.question - 1].options.length) {
        problems.add('Question ${s.question} has no option ${s.option}.');
      }
    }
    for (var q = 1; q <= questions.length; q++) {
      if (!seen.contains(q)) problems.add('Question $q has no answer.');
    }
    if (problems.isNotEmpty) throw OmrAiException(problems);
    return OmrAiKeyDraft(suggestions);
  }

  /// Explains a finished score.
  Future<OmrAiAnalysis> analyzeResult(OmrAiResultSummary summary) async {
    final analysis = await provider.analyzeResult(summary);
    final problems = <String>[
      if (analysis.summary.trim().isEmpty) 'The summary is empty.',
      if (analysis.weakTopics.any((t) => t.trim().isEmpty))
        'A weak topic is empty.',
      if (analysis.recommendations.any((r) => r.trim().isEmpty))
        'A recommendation is empty.',
      for (final q in analysis.questionsToRevisit)
        if (q < 1 || q > summary.outcomes.length)
          'There is no question $q.'
        else if (summary.outcomes[q - 1] == OmrOutcome.correct)
          'Question $q was answered correctly.',
    ];
    if (problems.isNotEmpty) throw OmrAiException(problems);
    return analysis;
  }

  /// Writes a practice test for a teacher to check.
  Future<List<OmrAiQuestion>> createPracticeTest(
    OmrAiPracticeRequest request,
  ) async => _checkQuestions(
    await provider.createPracticeTest(request),
    request.questions,
  );

  static List<OmrAiQuestion> _checkQuestions(
    List<OmrAiQuestion> questions,
    OmrAiQuestionRequest request,
  ) {
    String normal(String text) =>
        text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final problems = <String>[
      if (questions.length != request.count)
        'Expected ${request.count} questions, got ${questions.length}.',
    ];
    final texts = <String>{};
    for (var i = 0; i < questions.length; i++) {
      final q = questions[i];
      final name = 'Question ${i + 1}';
      if (q.text.trim().isEmpty) {
        problems.add('$name is empty.');
      } else if (!texts.add(normal(q.text))) {
        problems.add('$name repeats an earlier question.');
      }
      if (q.options.length != request.options) {
        problems.add(
          '$name has ${q.options.length} options instead of '
          '${request.options}.',
        );
      }
      if (q.options.any((o) => o.trim().isEmpty)) {
        problems.add('$name has an empty option.');
      } else if (q.options.map(normal).toSet().length != q.options.length) {
        problems.add('$name has the same option twice.');
      }
      final suggested = q.suggestedOption;
      if (suggested != null &&
          (suggested < 0 || suggested >= q.options.length)) {
        problems.add(
          '$name suggests an option that does not exist; the last one is '
          '${OmrTemplate.letterFor(request.options - 1)}.',
        );
      }
    }
    if (problems.isNotEmpty) throw OmrAiException(problems);
    return List.unmodifiable(questions);
  }
}
