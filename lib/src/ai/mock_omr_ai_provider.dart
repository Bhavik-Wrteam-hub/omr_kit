import '../scorer/omr_score.dart';
import 'omr_ai_models.dart';
import 'omr_ai_provider.dart';

/// A stand-in for tests. **It is not an AI** and its answers are made up.
///
/// It returns fixed, predictable data that passes all checks, so apps can test
/// their screens without a backend. All of its texts start with `[MOCK]`.
class MockOmrAiProvider implements OmrAiProvider {
  /// Creates the mock. [delay] imitates a slow network.
  const MockOmrAiProvider({this.delay = Duration.zero});

  /// Time to wait before every answer.
  final Duration delay;

  @override
  Future<List<OmrAiQuestion>> generateQuestions(
    OmrAiQuestionRequest request,
  ) async {
    await Future<void>.delayed(delay);
    return _questions(request, request.topic);
  }

  @override
  Future<List<OmrAiAnswerSuggestion>> suggestAnswerKey(
    List<OmrAiQuestion> questions,
  ) async {
    await Future<void>.delayed(delay);
    return [
      for (var i = 0; i < questions.length; i++)
        OmrAiAnswerSuggestion(
          question: i + 1,
          option: questions[i].suggestedOption ?? 0,
          reason: '[MOCK] No real reason.',
        ),
    ];
  }

  @override
  Future<OmrAiAnalysis> analyzeResult(OmrAiResultSummary summary) async {
    await Future<void>.delayed(delay);
    final wrong = [
      for (var i = 0; i < summary.outcomes.length; i++)
        if (summary.outcomes[i] == OmrOutcome.wrong) i + 1,
    ];
    return OmrAiAnalysis(
      summary: '[MOCK] ${wrong.length} wrong answers.',
      weakTopics: {for (final q in wrong) ?summary.topics[q]}.toList(),
      recommendations: const ['[MOCK] Practice more.'],
      questionsToRevisit: wrong,
    );
  }

  @override
  Future<List<OmrAiQuestion>> createPracticeTest(
    OmrAiPracticeRequest request,
  ) async {
    await Future<void>.delayed(delay);
    final topics = request.analysis.weakTopics;
    return _questions(
      request.questions,
      topics.isEmpty ? request.questions.topic : topics.join(', '),
    );
  }

  static List<OmrAiQuestion> _questions(
    OmrAiQuestionRequest request,
    String topic,
  ) => [
    for (var i = 0; i < request.count; i++)
      OmrAiQuestion(
        text: '[MOCK] Question ${i + 1} about $topic',
        options: [
          for (var o = 0; o < request.options; o++) '[MOCK] Option ${o + 1}',
        ],
        suggestedOption: i % request.options,
        topic: topic,
      ),
  ];
}
