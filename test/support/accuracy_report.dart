import 'dart:math' as math;

import 'package:omr_kit/omr_kit.dart';

import 'synthetic_sheet.dart';

/// Compares scan results with what was really filled in.
class AccuracyReport {
  final Map<String, _Row> _rows = {};

  /// Every reading that claims something the sheet does not say.
  final List<String> wrong = [];

  /// Every readable mark that was passed to a person instead.
  final List<String> unclear = [];

  void add(String condition, FilledSheet sheet, OmrResult result) {
    final row = _rows.putIfAbsent(condition, _Row.new);
    void check(String what, OmrReading reading, Set<int> expected) {
      row.total++;
      for (var i = 0; i < reading.fillValues.length; i++) {
        final fill = reading.fillValues[i];
        if (expected.contains(i)) {
          row.lowestFilled = math.min(row.lowestFilled, fill);
        } else {
          row.highestEmpty = math.max(row.highestEmpty, fill);
        }
      }
      if (reading.status == OmrAnswerStatus.unclear) {
        row.unclear++;
        unclear.add('$condition: $what ${_describe(reading)}');
        return;
      }
      final status = switch (expected.length) {
        0 => OmrAnswerStatus.blank,
        1 => OmrAnswerStatus.filled,
        _ => OmrAnswerStatus.multiple,
      };
      final got = reading.selected.toSet();
      if (reading.status == status &&
          got.length == expected.length &&
          got.containsAll(expected)) {
        row.correct++;
      } else {
        final want = expected.map(OmrTemplate.letterFor).join();
        wrong.add(
          '$condition: $what expected ${want.isEmpty ? 'blank' : want}, '
          'read ${_describe(reading)}',
        );
      }
    }

    for (final a in result.answers) {
      check('Q${a.question}', a, sheet.answers[a.question] ?? const {});
    }
    for (var i = 0; i < result.rollDigits.length; i++) {
      check('roll digit ${i + 1}', result.rollDigits[i], {
        if (sheet.roll.isNotEmpty) int.parse(sheet.roll[i]),
      });
    }
    final set = result.setReading;
    if (set != null) {
      check('set', set, {
        if (sheet.set.isNotEmpty) sheet.template.setLabels.indexOf(sheet.set),
      });
    }
    if (result.testId != sheet.testId) row.missingCodes++;
    row.scans++;
  }

  static String _describe(OmrReading r) =>
      '${r.status.name} ${r.text} '
      '[${r.fillValues.map((v) => v.toStringAsFixed(2)).join(' ')}]';

  int get total => _rows.values.fold(0, (s, r) => s + r.total);
  int get correct => _rows.values.fold(0, (s, r) => s + r.correct);
  int get missingCodes => _rows.values.fold(0, (s, r) => s + r.missingCodes);
  double get accuracy => correct / total;

  @override
  String toString() {
    final out = StringBuffer('\nAccuracy by condition\n');
    out.writeln(
      '  ${'condition'.padRight(26)}${'sheets'.padLeft(7)}'
      '${'readings'.padLeft(10)}${'correct'.padLeft(9)}'
      '${'unclear'.padLeft(9)}${'wrong'.padLeft(7)}${'no QR'.padLeft(7)}'
      '${'empty max'.padLeft(11)}${'filled min'.padLeft(12)}',
    );
    for (final MapEntry(:key, value: r) in _rows.entries) {
      out.writeln(
        '  ${key.padRight(26)}${'${r.scans}'.padLeft(7)}'
        '${'${r.total}'.padLeft(10)}${'${r.correct}'.padLeft(9)}'
        '${'${r.unclear}'.padLeft(9)}'
        '${'${r.total - r.correct - r.unclear}'.padLeft(7)}'
        '${'${r.missingCodes}'.padLeft(7)}'
        '${r.highestEmpty.toStringAsFixed(2).padLeft(11)}'
        '${(r.lowestFilled > 1 ? '-' : r.lowestFilled.toStringAsFixed(2)).padLeft(12)}',
      );
    }
    out
      ..writeln(
        '  Total: $correct of $total correct '
        '(${(accuracy * 100).toStringAsFixed(2)}%), '
        '${unclear.length} unclear, ${wrong.length} wrong',
      )
      ..writeln('Wrong readings: ${wrong.isEmpty ? 'none' : ''}');
    for (final w in wrong) {
      out.writeln('  $w');
    }
    if (unclear.isNotEmpty) {
      out.writeln('Sent to review: ');
      for (final u in unclear.take(40)) {
        out.writeln('  $u');
      }
    }
    return '$out';
  }
}

class _Row {
  int scans = 0;
  int total = 0;
  int correct = 0;
  int unclear = 0;
  int missingCodes = 0;
  double highestEmpty = 0;
  double lowestFilled = 2;
}
