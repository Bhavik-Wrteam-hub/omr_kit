import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';

import '../support/accuracy_report.dart';
import '../support/accuracy_run.dart';
import '../support/synthetic_sheet.dart';

void main() {
  test('curled paper', () async {
    await expectAccurate([
      for (final curl in Curl.values)
        for (final mm in [2.0, 4.0])
          Condition('${curl.name} $mm mm', Shot(curlMm: mm, curl: curl)),
    ], sheetsPerTemplate: 1);
  });

  // Paper that moves a whole row must never be read one row off.
  test('hopelessly curled paper is reported, not misread', () async {
    final report = AccuracyReport();
    final problems = <OmrErrorCode, int>{};
    final scanner = OmrScanner(
      config: const OmrScanConfig(includePageImage: false),
    );
    var seed = 100;
    for (final curl in Curl.values) {
      for (final mm in [6.5, 8.0, 10.0, 13.0]) {
        for (final template in [normalTemplate, denseTemplate]) {
          final sheet = FilledSheet.random(template, seed: ++seed);
          final photo = photograph(
            drawFilledPage(sheet, seed: seed),
            Shot(curlMm: mm, curl: curl),
          );
          try {
            final result = await scanner.scan(photo, template: template);
            report.add('$mm mm', sheet, result);
          } on OmrException catch (e) {
            problems.update(e.code, (n) => n + 1, ifAbsent: () => 1);
          }
        }
      }
    }
    // ignore: avoid_print
    print('Rejected photos: $problems, wrong readings: ${report.wrong}');
    expect(report.wrong, isEmpty);
  });
}
