// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:convert';

import '../models/omr_template.dart';

/// Content of the QR code printed on every page.
///
/// It names the exact template, so the scanner can refuse a sheet that was
/// printed from another one instead of reading the wrong positions.
class SheetCode {
  const SheetCode({
    required this.layoutVersion,
    required this.questions,
    required this.options,
    required this.rollDigits,
    required this.sets,
    required this.page,
    required this.pageCount,
    required this.testId,
  });

  SheetCode.of(OmrTemplate template, {required this.page, required this.testId})
    : layoutVersion = OmrTemplate.currentLayoutVersion,
      questions = template.questions,
      options = template.options,
      rollDigits = template.rollDigits,
      sets = template.sets,
      pageCount = template.pageCount;

  static const String _magic = 'OMRK';

  /// Longest test ID in UTF-8 bytes. Together with the other fields this
  /// always fits the fixed QR version.
  static const int maxTestIdBytes = 32;

  final int layoutVersion;
  final int questions;
  final int options;
  final int rollDigits;
  final int sets;
  final int page;
  final int pageCount;
  final String testId;

  String encode() => [
    _magic,
    layoutVersion,
    questions,
    options,
    rollDigits,
    sets,
    page,
    pageCount,
    testId,
  ].join('|');

  /// Returns null when [text] was not written by this package.
  static SheetCode? tryParse(String text) {
    final parts = text.split('|');
    if (parts.length < 9 || parts.first != _magic) return null;
    final numbers = [for (final p in parts.sublist(1, 8)) int.tryParse(p)];
    if (numbers.contains(null)) return null;
    return SheetCode(
      layoutVersion: numbers[0]!,
      questions: numbers[1]!,
      options: numbers[2]!,
      rollDigits: numbers[3]!,
      sets: numbers[4]!,
      page: numbers[5]!,
      pageCount: numbers[6]!,
      testId: parts.sublist(8).join('|'),
    );
  }

  bool matches(OmrTemplate template) =>
      layoutVersion == OmrTemplate.currentLayoutVersion &&
      questions == template.questions &&
      options == template.options &&
      rollDigits == template.rollDigits &&
      sets == template.sets;

  static void validateTestId(String testId) {
    if (testId.trim().isEmpty) {
      throw ArgumentError.value(testId, 'testId', 'must not be empty');
    }
    if (utf8.encode(testId).length > maxTestIdBytes) {
      throw ArgumentError.value(
        testId,
        'testId',
        'must be at most $maxTestIdBytes bytes long',
      );
    }
    if (testId.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw ArgumentError.value(
        testId,
        'testId',
        'must not contain control characters',
      );
    }
  }
}
