import 'package:flutter/foundation.dart';

import '../layout/sheet_layout.dart';

/// Describes an answer sheet: how many questions, options, roll number digits
/// and question-paper sets it has.
///
/// The template is the single source of truth for bubble positions. The same
/// template must be used to generate a sheet and to scan it, so store it (see
/// [toJson]) together with the test it belongs to.
///
/// ```dart
/// final template = OmrTemplate.standard(
///   questions: 50, options: 4, rollDigits: 6, sets: 4);
/// ```
@immutable
class OmrTemplate {
  /// Creates the standard A4 answer sheet.
  ///
  /// * [questions]: 1 to 200.
  /// * [options]: 2 to 5 options per question, labelled A to E.
  /// * [rollDigits]: 0 to 12 digits. 0 leaves out the roll number grid.
  /// * [sets]: 1 to 8 question-paper sets, labelled A to H. 1 leaves out the
  ///   set column, and every sheet then belongs to set A.
  ///
  /// Throws a [RangeError] when a value is outside its range.
  factory OmrTemplate.standard({
    required int questions,
    int options = 4,
    int rollDigits = 6,
    int sets = 1,
  }) {
    RangeError.checkValueInInterval(questions, 1, maxQuestions, 'questions');
    RangeError.checkValueInInterval(options, minOptions, maxOptions, 'options');
    RangeError.checkValueInInterval(rollDigits, 0, maxRollDigits, 'rollDigits');
    RangeError.checkValueInInterval(sets, 1, maxSets, 'sets');
    return OmrTemplate._(
      questions: questions,
      options: options,
      rollDigits: rollDigits,
      sets: sets,
    );
  }

  const OmrTemplate._({
    required this.questions,
    required this.options,
    required this.rollDigits,
    required this.sets,
  });

  /// Restores a template saved with [toJson].
  ///
  /// Throws a [FormatException] when the data is not a valid template, or was
  /// written by a newer version of this package with a different sheet layout.
  factory OmrTemplate.fromJson(Map<String, Object?> json) {
    int read(String key) {
      final value = json[key];
      if (value is! int) {
        throw FormatException('OmrTemplate: "$key" must be an integer', json);
      }
      return value;
    }

    final version = read('layoutVersion');
    if (version != currentLayoutVersion) {
      throw FormatException(
        'OmrTemplate: layout version $version is not supported '
        '(this package supports version $currentLayoutVersion)',
        json,
      );
    }
    try {
      return OmrTemplate.standard(
        questions: read('questions'),
        options: read('options'),
        rollDigits: read('rollDigits'),
        sets: read('sets'),
      );
    } on RangeError catch (e) {
      throw FormatException(
        'OmrTemplate: "${e.name}" is ${e.invalidValue}, '
        'expected ${e.start} to ${e.end}',
        json,
      );
    }
  }

  /// Largest supported number of questions.
  static const int maxQuestions = 200;

  /// Smallest supported number of options per question.
  static const int minOptions = 2;

  /// Largest supported number of options per question.
  static const int maxOptions = 5;

  /// Largest supported number of roll number digits.
  static const int maxRollDigits = 12;

  /// Largest supported number of question-paper sets.
  static const int maxSets = 8;

  /// Version of the bubble positions produced by this package. It is stored in
  /// the JSON and in the QR code of every sheet, so that a sheet printed with
  /// another layout is rejected instead of being misread.
  static const int currentLayoutVersion = 1;

  /// Number of questions on the sheet.
  final int questions;

  /// Number of options per question.
  final int options;

  /// Number of roll number digits, or 0 when the sheet has no roll number.
  final int rollDigits;

  /// Number of question-paper sets. 1 means the sheet has no set column.
  final int sets;

  /// Labels of the options, for example `[A, B, C, D]`.
  List<String> get optionLabels => [
    for (var i = 0; i < options; i++) letterFor(i),
  ];

  /// Labels of the sets, for example `[A, B]`.
  List<String> get setLabels => [for (var i = 0; i < sets; i++) letterFor(i)];

  /// Number of A4 pages needed to keep the bubbles large enough to scan.
  int get pageCount => SheetLayout.of(this).pages.length;

  /// Question numbers printed on [page]. Pages and questions start at 1.
  ///
  /// Throws a [RangeError] when the sheet has no such page.
  List<int> questionsOnPage(int page) {
    RangeError.checkValueInInterval(page, 1, pageCount, 'page');
    final layout = SheetLayout.of(this).pages[page - 1];
    return [for (final row in layout.questions) row.question];
  }

  /// The letter for a zero-based option or set index: 0 is A, 1 is B.
  static String letterFor(int index) => String.fromCharCode(0x41 + index);

  /// Converts this template to JSON-compatible data.
  Map<String, Object?> toJson() => {
    'layoutVersion': currentLayoutVersion,
    'questions': questions,
    'options': options,
    'rollDigits': rollDigits,
    'sets': sets,
  };

  @override
  bool operator ==(Object other) =>
      other is OmrTemplate &&
      other.questions == questions &&
      other.options == options &&
      other.rollDigits == rollDigits &&
      other.sets == sets;

  @override
  int get hashCode => Object.hash(questions, options, rollDigits, sets);

  @override
  String toString() =>
      'OmrTemplate(questions: $questions, options: $options, '
      'rollDigits: $rollDigits, sets: $sets)';
}
