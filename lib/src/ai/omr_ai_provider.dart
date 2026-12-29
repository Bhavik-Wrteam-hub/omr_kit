import 'omr_ai_models.dart';

/// Connects omr_kit to an AI model of your choice. Optional: scanning and
/// scoring never use it.
///
/// Implement it with calls to **your own backend**, and let the backend talk
/// to the AI service. Do not put the API key of an AI service in an app.
/// Everything in an app can be extracted, including keys passed at build time.
///
/// ```dart
/// class MyAiProvider implements OmrAiProvider {
///   @override
///   Future<List<OmrAiQuestion>> generateQuestions(
///     OmrAiQuestionRequest request,
///   ) async {
///     final json = await myBackend.post('/questions', request.toJson());
///     return [for (final q in json['questions']) OmrAiQuestion.fromJson(q)];
///   }
///   // ...
/// }
/// ```
///
/// Use it through `OmrAiAssistant`, which checks every answer of the model.
///
/// A provider only ever sees questions and finished scores. Reading bubbles
/// and calculating marks stays with the scanner and the scorer.
abstract class OmrAiProvider {
  /// Allows subclasses to have constant constructors.
  const OmrAiProvider();

  /// Writes new questions.
  Future<List<OmrAiQuestion>> generateQuestions(OmrAiQuestionRequest request);

  /// Suggests the correct option for each of [questions].
  Future<List<OmrAiAnswerSuggestion>> suggestAnswerKey(
    List<OmrAiQuestion> questions,
  );

  /// Explains a finished score.
  Future<OmrAiAnalysis> analyzeResult(OmrAiResultSummary summary);

  /// Writes questions that practice the weak topics of an analysis.
  Future<List<OmrAiQuestion>> createPracticeTest(OmrAiPracticeRequest request);
}
