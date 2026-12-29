import 'package:flutter/foundation.dart';

import 'omr_template.dart';

/// The correct answers of one question-paper set.
///
/// ```dart
/// final key = OmrAnswerKey.fromString('ABCDABCDAB');
/// ```
@immutable
class OmrAnswerKey {
  /// Creates a key from the answers in question order.
  ///
  /// Each entry holds the option letters of one question. Most entries are a
  /// single letter, such as `B`. Give several letters, such as `AC`, when a
  /// question has more than one correct option.
  ///
  /// Throws a [FormatException] when an entry is empty, repeats a letter, or
  /// uses anything but the letters A to E.
  factory OmrAnswerKey(List<String> answers) {
    final parsed = <Set<int>>[];
    for (var i = 0; i < answers.length; i++) {
      final letters = answers[i].trim().toUpperCase();
      final options = <int>{};
      for (final unit in letters.codeUnits) {
        final index = unit - 0x41;
        if (index < 0 || index >= OmrTemplate.maxOptions) {
          throw FormatException(
            'Question ${i + 1}: expected letters A to E',
            answers[i],
          );
        }
        if (!options.add(index)) {
          throw FormatException(
            'Question ${i + 1}: repeated letter',
            answers[i],
          );
        }
      }
      if (options.isEmpty) {
        throw FormatException('Question ${i + 1}: no answer given', answers[i]);
      }
      parsed.add(Set.unmodifiable(options.toList()..sort()));
    }
    if (parsed.isEmpty) {
      throw const FormatException('An answer key needs at least one answer');
    }
    return OmrAnswerKey._(List.unmodifiable(parsed));
  }

  const OmrAnswerKey._(this._answers);

  /// Creates a key with one letter per question: `'ABCD'` is four questions.
  /// Spaces and line breaks are ignored.
  factory OmrAnswerKey.fromString(String letters) =>
      OmrAnswerKey(letters.replaceAll(RegExp(r'\s'), '').split(''));

  /// Restores a key saved with [toJson]. Throws a [FormatException] when the
  /// data is not valid.
  factory OmrAnswerKey.fromJson(List<Object?> json) => OmrAnswerKey([
    for (final entry in json)
      if (entry is String)
        entry
      else
        throw FormatException('OmrAnswerKey: entries must be strings', json),
  ]);

  final List<Set<int>> _answers;

  /// Number of questions in the key.
  int get length => _answers.length;

  /// Zero-based indexes of the correct options of [question], which starts
  /// at 1.
  Set<int> correctOptions(int question) => _answers[question - 1];

  /// Letters of the correct options of [question], for example `B` or `AC`.
  String lettersFor(int question) =>
      _answers[question - 1].map(OmrTemplate.letterFor).join();

  /// Converts this key to JSON-compatible data: one string per question.
  List<String> toJson() => [for (var q = 1; q <= length; q++) lettersFor(q)];

  @override
  bool operator ==(Object other) =>
      other is OmrAnswerKey && listEquals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hashAll(toJson());

  @override
  String toString() => 'OmrAnswerKey(${toJson().join(' ')})';
}
