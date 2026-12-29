import 'dart:convert';
import 'dart:io';

import 'package:dartcv4/dartcv.dart' as cv;
import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';
import 'package:omr_kit/src/layout/sheet_layout.dart';

import 'support/accuracy_report.dart';
import 'support/synthetic_sheet.dart';

void main() {
  final template = OmrTemplate.standard(questions: 50, sets: 4);

  Future<int> pageCount(OmrTemplate t) async {
    final pdf = await OmrSheetGenerator.generate(t, title: 'T', testId: '1');
    expect(ascii.decode(pdf.sublist(0, 5)), '%PDF-');
    final text = latin1.decode(pdf);
    return RegExp(r'/Type\s*/Page\b').allMatches(text).length;
  }

  test('creates one PDF page per layout page', () async {
    expect(await pageCount(template), 1);
    final large = OmrTemplate.standard(questions: 200, options: 5, sets: 4);
    expect(await pageCount(large), large.pageCount);
  });

  test('rejects test IDs that do not fit the QR code', () {
    Future<void> generate(String id) =>
        OmrSheetGenerator.generate(template, title: 'T', testId: id);
    expect(generate(''), throwsArgumentError);
    expect(generate('  '), throwsArgumentError);
    expect(generate('x' * 33), throwsArgumentError);
    expect(generate('a\nb'), throwsArgumentError);
    expect(generate('x' * 32), completes);
  });

  test('draws scripts that the built-in font lacks as pictures', () async {
    Future<int> pictures(String title, String testId) async {
      final pdf = await OmrSheetGenerator.generate(
        template,
        title: title,
        testId: testId,
      );
      return '/SMask'.allMatches(latin1.decode(pdf)).length;
    }

    expect(await pictures('Prüfung é 1', 'T101'), 0);
    expect(await pictures('विज्ञान परीक्षा', 'T101'), 1);
    expect(await pictures('اختبار العلوم', 'علوم'), 2);
    expect(await pictures('理科' * 200, 'T101'), 1);
  });

  // Everything else tests drawings of the sheet. This one takes the PDF that
  // users print and renders it with an independent PDF engine.
  test('the real PDF can be scanned', () async {
    final directory = Directory.systemTemp.createTempSync('omr_kit_test');
    addTearDown(() => directory.deleteSync(recursive: true));
    final report = AccuracyReport();
    for (final t in [
      template,
      OmrTemplate.standard(questions: 180, options: 5, rollDigits: 12, sets: 8),
      OmrTemplate.standard(questions: 5, options: 2, rollDigits: 0),
    ]) {
      final sheet = FilledSheet.random(t, seed: t.questions);
      final pdf = File('${directory.path}/${t.questions}.pdf')
        ..writeAsBytesSync(
          await OmrSheetGenerator.generate(
            t,
            title: t == template ? 'विज्ञान परीक्षा' : 'Annual Examination',
            testId: sheet.testId,
          ),
        );
      const dpi = 254; // 10 pixels per millimetre.
      final prefix = '${directory.path}/${t.questions}_';
      final run = await Process.run('osascript', [
        '-l',
        'JavaScript',
        'test/support/rasterize_pdf.js',
        pdf.path,
        prefix,
        '$dpi',
      ]);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      for (final layout in SheetLayout.of(t).pages) {
        final page = cv.imread(
          '$prefix${layout.page}.png',
          flags: cv.IMREAD_GRAYSCALE,
        );
        fillBubbles(page, sheet, layout, scale: dpi / 25.4);
        final result = await OmrScanner().scan(
          photograph(page, const Shot(rotation: 5, tilt: (0.1, 0.15))),
          template: t,
        );
        expect(result.pages.single.page, layout.page);
        expect(result.templateVerified, isTrue);
        report.add('PDF, ${t.questions} questions', sheet, result);
      }
    }
    // ignore: avoid_print
    print(report);
    expect(report.wrong, isEmpty);
    expect(report.unclear, isEmpty);
  }, skip: Platform.isMacOS ? false : 'Needs PDFKit to render the PDF');
}
