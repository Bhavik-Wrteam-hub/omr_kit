import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';
import 'package:omr_kit/testing.dart';

import 'support/fake_result.dart';

/// Returns whatever a test wants, like a model that misbehaves.
class _Scripted extends OmrAiProvider {
  const _Scripted({
    this.questions = const [],
    this.answers = const [],
    this.analysis = const OmrAiAnalysis(summary: 'ok'),
  });

  final List<OmrAiQuestion> questions;
  final List<OmrAiAnswerSuggestion> answers;
  final OmrAiAnalysis analysis;

  @override
  Future<List<OmrAiQuestion>> generateQuestions(
    OmrAiQuestionRequest request,
  ) async => questions;

  @override
  Future<List<OmrAiAnswerSuggestion>> suggestAnswerKey(
    List<OmrAiQuestion> questions,
  ) async => answers;

  @override
  Future<OmrAiAnalysis> analyzeResult(OmrAiResultSummary summary) async =>
      analysis;

  @override
  Future<List<OmrAiQuestion>> createPracticeTest(
    OmrAiPracticeRequest request,
  ) async => questions;
}

void main() {
  const mock = OmrAiAssistant(MockOmrAiProvider());
  final request = OmrAiQuestionRequest(topic: 'Light', count: 2, options: 3);
  final template = OmrTemplate.standard(questions: 4);
  final score = OmrScorer.score(
    fakeResult(template, ['A', 'B', '', 'C'], roll: '987654'),
    answerKeys: {'A': OmrAnswerKey.fromString('AAAA')},
  );

  Matcher rejected(String problem) => throwsA(
    isA<OmrAiException>().having(
      (e) => e.problems,
      'problems',
      contains(contains(problem)),
    ),
  );

  test('the mock is recognisable and passes all checks', () async {
    final questions = await mock.generateQuestions(request);
    expect(questions, hasLength(2));
    expect(questions.map((q) => q.text), everyElement(startsWith('[MOCK]')));

    final analysis = await mock.analyzeResult(
      OmrAiResultSummary(score, topics: {2: 'Lenses', 4: 'Mirrors'}),
    );
    expect(analysis.questionsToRevisit, [2, 4]);
    expect(analysis.weakTopics, ['Lenses', 'Mirrors']);

    final practice = await mock.createPracticeTest(
      OmrAiPracticeRequest(questions: request, analysis: analysis),
    );
    expect(practice.first.text, contains('Lenses, Mirrors'));
  });

  test('a suggested key needs approval of every question', () async {
    final questions = await mock.generateQuestions(request);
    var draft = await mock.suggestAnswerKey(questions);
    expect(draft.openQuestions, [1, 2]);
    expect(draft.toAnswerKey, throwsStateError);

    draft = draft.approve(1);
    expect(draft.isApproved, isFalse);
    expect(draft.toAnswerKey, throwsStateError);

    draft = draft.approve(2, letters: 'C');
    expect(draft.toAnswerKey(), OmrAnswerKey(['A', 'C']));
    expect(() => draft.approve(3), throwsRangeError);
    expect(() => draft.approve(1, letters: 'X'), throwsFormatException);
  });

  test('rejects unusable questions', () async {
    const good = OmrAiQuestion(text: 'What?', options: ['1', '2', '3']);
    Future<void> check(List<OmrAiQuestion> questions, String problem) async {
      final assistant = OmrAiAssistant(_Scripted(questions: questions));
      await expectLater(
        assistant.generateQuestions(request),
        rejected(problem),
      );
      await expectLater(
        assistant.createPracticeTest(
          OmrAiPracticeRequest(
            questions: request,
            analysis: const OmrAiAnalysis(summary: 's'),
          ),
        ),
        rejected(problem),
      );
    }

    OmrAiQuestion bad({
      String text = 'Why?',
      List<String> options = const ['1', '2', '3'],
      int? suggested,
    }) =>
        OmrAiQuestion(text: text, options: options, suggestedOption: suggested);
    await check([good], 'Expected 2 questions');
    await check([good, bad(text: ' ')], 'is empty');
    await check([good, bad(text: ' what? ')], 'repeats');
    await check([
      good,
      bad(options: ['1', '2']),
    ], '2 options instead of 3');
    await check([
      good,
      bad(options: ['1', '', '3']),
    ], 'empty option');
    await check([
      good,
      bad(options: ['a', 'A ', 'b']),
    ], 'same option twice');
    await check([good, bad(suggested: 3)], 'does not exist');
  });

  test('rejects unusable answers and analyses', () async {
    final questions = await mock.generateQuestions(request);
    Future<void> check(List<(int, int)> answers, String problem) => expectLater(
      OmrAiAssistant(
        _Scripted(
          answers: [
            for (final (q, o) in answers)
              OmrAiAnswerSuggestion(question: q, option: o),
          ],
        ),
      ).suggestAnswerKey(questions),
      rejected(problem),
    );
    await check([(1, 0)], 'Question 2 has no answer');
    await check([(1, 0), (1, 1), (2, 0)], 'two answers');
    await check([(1, 0), (2, 3)], 'no option 3');
    await check([(1, 0), (2, 0), (3, 0)], 'no question 3');

    Future<void> analysis(OmrAiAnalysis analysis, String problem) =>
        expectLater(
          OmrAiAssistant(
            _Scripted(analysis: analysis),
          ).analyzeResult(OmrAiResultSummary(score)),
          rejected(problem),
        );
    await analysis(const OmrAiAnalysis(summary: ''), 'summary is empty');
    await analysis(
      const OmrAiAnalysis(summary: 's', questionsToRevisit: [9]),
      'no question 9',
    );
    await analysis(
      const OmrAiAnalysis(summary: 's', questionsToRevisit: [1]),
      'answered correctly',
    );
  });

  test('JSON round trips and rejects wrong types', () {
    Map<String, Object?> viaText(Map<String, Object?> json) =>
        jsonDecode(jsonEncode(json)) as Map<String, Object?>;
    const question = OmrAiQuestion(
      text: 'Q',
      options: ['a', 'b'],
      suggestedOption: 1,
      topic: 't',
      explanation: 'e',
    );
    expect(
      OmrAiQuestion.fromJson(viaText(question.toJson())).toJson(),
      question.toJson(),
    );
    const analysis = OmrAiAnalysis(
      summary: 's',
      weakTopics: ['w'],
      recommendations: ['r'],
      questionsToRevisit: [2],
    );
    expect(
      OmrAiAnalysis.fromJson(viaText(analysis.toJson())).toJson(),
      analysis.toJson(),
    );
    for (final json in <Map<String, Object?>>[
      {'text': 'Q'},
      {'text': 1, 'options': <String>[]},
      {
        'text': 'Q',
        'options': [1],
      },
      {
        'text': 'Q',
        'options': ['a'],
        'suggestedOption': 'A',
      },
    ]) {
      expect(() => OmrAiQuestion.fromJson(json), throwsFormatException);
    }
    expect(
      () => OmrAiAnswerSuggestion.fromJson({'question': 1}),
      throwsFormatException,
    );
  });

  test('a summary for the model has no personal data', () {
    final text = jsonEncode(OmrAiResultSummary(score).toJson());
    expect(text, isNot(contains('987654')));
    expect(text, isNot(contains('T101')));
    expect(text, contains('"total":1'));
  });

  test('the scanner and scorer do not use AI', () {
    final sources = [
      for (final part in ['scanner', 'scorer', 'generator', 'layout', 'models'])
        ...Directory('lib/src/$part').listSync().whereType<File>(),
    ];
    expect(sources, isNotEmpty);
    for (final file in sources) {
      expect(file.readAsStringSync(), isNot(contains('/ai/')));
    }
    expect(
      File('lib/omr_kit.dart').readAsStringSync(),
      isNot(contains('mock')),
    );
  });
}
