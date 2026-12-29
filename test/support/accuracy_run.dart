import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';

import 'accuracy_report.dart';
import 'synthetic_sheet.dart';

/// One kind of photo to test.
class Condition {
  const Condition(this.name, this.shot, {this.pen = Pen.ink, this.change});

  final String name;
  final Shot shot;
  final Pen pen;

  /// Changes the answers, for example to add double marks.
  final FilledSheet Function(FilledSheet sheet)? change;
}

final OmrTemplate normalTemplate = OmrTemplate.standard(
  questions: 50,
  options: 4,
  rollDigits: 6,
  sets: 4,
);
final OmrTemplate denseTemplate = OmrTemplate.standard(
  questions: 100,
  options: 5,
  rollDigits: 10,
  sets: 8,
);
final OmrTemplate smallTemplate = OmrTemplate.standard(
  questions: 10,
  options: 2,
  rollDigits: 3,
);

/// Scans every condition with three templates and different answers, prints
/// the accuracy and lists every wrong reading.
///
/// A wrong reading always fails. Passing a readable mark to a person is safe,
/// so a small share of that is accepted.
Future<void> expectAccurate(
  List<Condition> conditions, {
  int sheetsPerTemplate = 2,
}) async {
  final report = AccuracyReport();
  final scanner = OmrScanner(
    config: const OmrScanConfig(includePageImage: false),
  );
  var seed = 0;
  final jobs = [
    for (final condition in conditions)
      for (final template in [normalTemplate, denseTemplate, smallTemplate])
        for (var i = 0; i < sheetsPerTemplate; i++)
          (condition, template, ++seed),
  ];
  // A few at a time; every photo takes tens of megabytes.
  const parallel = 3;
  for (var from = 0; from < jobs.length; from += parallel) {
    final done = await Future.wait([
      for (final (condition, template, seed) in jobs.skip(from).take(parallel))
        () async {
          final (sheet, photo) = await _takePhoto(condition, template, seed);
          final result = await scanner.scan(photo, template: template);
          return (condition.name, sheet, result);
        }(),
    ]);
    for (final (name, sheet, result) in done) {
      report.add(name, sheet, result);
    }
  }
  // The report is part of what these tests are for.
  // ignore: avoid_print
  print(report);
  expect(report.wrong, isEmpty);
  expect(report.accuracy, greaterThanOrEqualTo(0.99));
}

Future<(FilledSheet, Uint8List)> _takePhoto(
  Condition condition,
  OmrTemplate template,
  int seed,
) => Isolate.run(() {
  var sheet = FilledSheet.random(template, seed: seed);
  sheet = condition.change?.call(sheet) ?? sheet;
  final page = drawFilledPage(sheet, pen: condition.pen, seed: seed);
  return (sheet, photograph(page, condition.shot));
});
