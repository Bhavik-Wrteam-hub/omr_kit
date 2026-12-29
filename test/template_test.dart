import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';

void main() {
  test('JSON round trip through text keeps every field', () {
    for (final t in [
      OmrTemplate.standard(questions: 50, options: 4, rollDigits: 6, sets: 4),
      OmrTemplate.standard(questions: 1, options: 2, rollDigits: 0, sets: 1),
      OmrTemplate.standard(questions: 200, options: 5, rollDigits: 12, sets: 8),
    ]) {
      final text = jsonEncode(t.toJson());
      final back = OmrTemplate.fromJson(
        jsonDecode(text) as Map<String, Object?>,
      );
      expect(back, t);
      expect(back.hashCode, t.hashCode);
      expect(jsonEncode(back.toJson()), text);
    }
  });

  test('rejects values outside the supported range', () {
    void bad({int q = 10, int o = 4, int r = 6, int s = 1}) => expect(
      () => OmrTemplate.standard(
        questions: q,
        options: o,
        rollDigits: r,
        sets: s,
      ),
      throwsRangeError,
      reason: 'q=$q o=$o r=$r s=$s',
    );
    bad(q: 0);
    bad(q: 201);
    bad(o: 1);
    bad(o: 6);
    bad(r: -1);
    bad(r: 13);
    bad(s: 0);
    bad(s: 9);
  });

  test('fromJson explains invalid data with a FormatException', () {
    final good = OmrTemplate.standard(questions: 10).toJson();
    for (final broken in <Map<String, Object?>>[
      {...good, 'questions': 500},
      {...good, 'questions': '10'},
      {...good, 'options': null},
      {...good, 'layoutVersion': 99},
      {},
    ]) {
      expect(() => OmrTemplate.fromJson(broken), throwsFormatException);
    }
  });

  test('labels and page questions', () {
    final t = OmrTemplate.standard(questions: 50, options: 4, sets: 3);
    expect(t.optionLabels, ['A', 'B', 'C', 'D']);
    expect(t.setLabels, ['A', 'B', 'C']);
    expect(t.pageCount, 1);
    expect(t.questionsOnPage(1), [for (var q = 1; q <= 50; q++) q]);
    expect(() => t.questionsOnPage(2), throwsRangeError);
  });

  group('OmrAnswerKey', () {
    test('parses letters and round trips', () {
      final key = OmrAnswerKey(['A', 'bd', 'C']);
      expect(key.length, 3);
      expect(key.correctOptions(2), {1, 3});
      expect(
        OmrAnswerKey.fromJson(
          jsonDecode(jsonEncode(key.toJson())) as List<Object?>,
        ),
        key,
      );
      expect(OmrAnswerKey.fromString('AB CD\nA').length, 5);
    });

    test('rejects invalid entries', () {
      for (final bad in [
        <String>[],
        ['A', ''],
        ['F'],
        ['1'],
        ['AA'],
      ]) {
        expect(() => OmrAnswerKey(bad), throwsFormatException);
      }
    });
  });
}
