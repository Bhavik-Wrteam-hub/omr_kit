import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dartcv4/dartcv.dart' as cv;
import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/omr_kit.dart';
import 'package:omr_kit/src/layout/sheet_layout.dart';

import 'support/accuracy_run.dart';
import 'support/synthetic_sheet.dart';

void main() {
  final scanner = OmrScanner();

  test('returns roll number, set, test ID, fill values and images', () async {
    final sheet = FilledSheet(
      normalTemplate,
      answers: {
        for (var q = 1; q <= 50; q++) q: {q % 4},
      },
      roll: '907154',
      set: 'C',
      testId: 'Phy|2026 é',
    );
    final photo = photograph(drawFilledPage(sheet), const Shot(rotation: 10));
    final result = await scanner.scan(photo, template: normalTemplate);

    expect(result.rollNumber, '907154');
    expect(result.setCode, 'C');
    expect(result.testId, 'Phy|2026 é');
    expect(result.templateVerified, isTrue);
    expect(result.unclearAnswers, isEmpty);
    expect(result.missingPages, isEmpty);
    expect(result.answers, hasLength(50));

    final first = result.answerFor(1)!;
    expect(first.text, 'B');
    expect(first.fillValues, hasLength(4));
    expect(first.fillValues[1], greaterThan(0.8));
    expect(first.fillValues[0], lessThan(0.15));
    expect(first.confidence, inInclusiveRange(0.5, 1));

    // The page image is upright and a filled bubble is where it is said to be.
    final page = cv.imdecode(result.pages.single.image!, cv.IMREAD_GRAYSCALE);
    final original = cv.imdecode(photo, cv.IMREAD_GRAYSCALE);
    for (final answer in result.answers) {
      for (var i = 0; i < 4; i++) {
        final b = answer.bubbles[i];
        final inPage = _brightness(
          page,
          Offset(b.pagePosition.dx * page.cols, b.pagePosition.dy * page.rows),
        );
        final inPhoto = _brightness(original, b.imagePosition);
        final filled = answer.selected.contains(i);
        expect(inPage, filled ? lessThan(110) : greaterThan(130));
        expect(inPhoto, filled ? lessThan(110) : greaterThan(130));
      }
    }
  });

  test('never guesses a half-filled bubble', () async {
    // The half-filled bubbles are always black, also on a pencil sheet.
    final statuses = <(Pen, double), Set<OmrAnswerStatus>>{};
    for (final (pen, share) in [
      for (final pen in [Pen.ink, Pen.pencil, Pen.lightPencil])
        for (final share in [0.3, 0.4, 0.5]) (pen, share),
    ]) {
      final base = FilledSheet.random(normalTemplate, seed: 3);
      final questions = [for (var q = 1; q <= 50; q += 5) q];
      final sheet = FilledSheet(
        normalTemplate,
        answers: {...base.answers, for (final q in questions) q: const {}},
        roll: base.roll,
        set: base.set,
        partial: {for (final q in questions) q: (q % 4, share)},
      );
      final result = await scanner.scan(
        photograph(drawFilledPage(sheet, pen: pen)),
        template: normalTemplate,
      );
      statuses[(pen, share)] = {
        for (final q in questions) result.answerFor(q)!.status,
      };
    }
    for (final MapEntry(:key, :value) in statuses.entries) {
      expect(value, {OmrAnswerStatus.unclear}, reason: '$key');
    }
  });

  test('a faint smudge on a blank sheet is not an answer', () async {
    final page = drawFilledPage(
      FilledSheet(normalTemplate, answers: const {}, set: ''),
    );
    final b = SheetLayout.of(normalTemplate).pages[0].questions[9].bubbles[2];
    cv.circle(
      page,
      cv.Point((b.x * 10).round(), (b.y * 10).round()),
      24,
      cv.Scalar.all(205),
      thickness: -1,
    );
    final result = await scanner.scan(
      photograph(page),
      template: normalTemplate,
    );
    final smudged = result.answerFor(10)!;
    expect(smudged.status, isNot(OmrAnswerStatus.filled));
    expect(
      result.answers.where((a) => a.question != 10).map((a) => a.status),
      everyElement(OmrAnswerStatus.blank),
    );
  });

  test('covered bubbles are unclear, the others are still read', () async {
    final sheet = FilledSheet.random(normalTemplate, seed: 8);
    for (final gray in [255.0, 60.0]) {
      final page = drawFilledPage(sheet);
      final rows = SheetLayout.of(normalTemplate).pages[0].questions;
      final from = rows[2].bubbles.first; // Questions 3 to 5.
      final to = rows[4].bubbles.last;
      cv.rectangle(
        page,
        cv.Rect(
          ((from.x - 4) * 10).round(),
          ((from.y - 3) * 10).round(),
          ((to.x - from.x + 8) * 10).round(),
          ((to.y - from.y + 6) * 10).round(),
        ),
        cv.Scalar.all(gray),
        thickness: -1,
      );
      final result = await scanner.scan(
        photograph(page),
        template: normalTemplate,
      );
      for (final a in result.answers) {
        final covered = a.question >= 3 && a.question <= 5;
        if (covered) {
          expect(a.status, OmrAnswerStatus.unclear, reason: '$gray $a');
        } else {
          expect(a.selected.toSet(), sheet.answers[a.question], reason: '$a');
        }
      }
    }
  });

  test('applies the EXIF rotation of phone photos', () async {
    final sheet = FilledSheet.random(normalTemplate, seed: 4);
    final upright = cv.imdecode(
      photograph(drawFilledPage(sheet)),
      cv.IMREAD_GRAYSCALE,
    );
    // Stored sideways, with a tag that says how to turn it back.
    final stored = upright.rotate(cv.ROTATE_90_COUNTERCLOCKWISE);
    final (_, jpeg) = cv.imencode('.jpg', stored);
    final result = await scanner.scan(
      _withExifOrientation(jpeg, 6),
      template: normalTemplate,
    );
    expect(result.rollNumber, sheet.roll);
    expect(result.pages.single.photoSize.width, upright.cols);
    final b = result.answerFor(1)!.bubbles[sheet.answers[1]!.single];
    expect(_brightness(upright, b.imagePosition), lessThan(110));
  });

  test('reads a sheet with two pages in any order', () async {
    final template = OmrTemplate.standard(
      questions: 200,
      options: 5,
      rollDigits: 8,
      sets: 3,
    );
    expect(template.pageCount, 2);
    final sheet = FilledSheet.random(template, seed: 12);
    final photos = [
      for (final page in [2, 1]) photograph(drawFilledPage(sheet, page: page)),
    ];
    final result = await scanner.scanPages(photos, template: template);
    expect(result.pages.map((p) => p.page), [1, 2]);
    expect(result.missingPages, isEmpty);
    expect(result.rollNumber, sheet.roll);
    expect(result.setCode, sheet.set);
    expect({
      for (final a in result.answers) a.question: a.selected.toSet(),
    }, sheet.answers);

    final onePage = await scanner.scan(photos.first, template: template);
    expect(onePage.missingPages, [1]);
    expect(() => OmrResult.merge([onePage, onePage]), throwsArgumentError);
  });

  test('does not block the calling isolate', () async {
    final photo = photograph(drawFilledPage(FilledSheet.random(denseTemplate)));
    var longest = Duration.zero;
    final watch = Stopwatch()..start();
    var last = watch.elapsed;
    final timer = Timer.periodic(const Duration(milliseconds: 2), (_) {
      final now = watch.elapsed;
      if (now - last > longest) longest = now - last;
      last = now;
    });
    await scanner.scan(photo, template: denseTemplate);
    final total = watch.elapsed;
    timer.cancel();
    expect(timer.tick, greaterThan(5));
    expect(longest, lessThan(total * 0.5));
  });

  group('errors', () {
    Matcher fails(OmrErrorCode code) => throwsA(
      isA<OmrException>()
          .having((e) => e.code, 'code', code)
          .having((e) => e.message, 'message', isNotEmpty),
    );
    final sheet = FilledSheet.random(normalTemplate, seed: 2);

    test('invalidImage', () async {
      final photo = photograph(drawFilledPage(sheet));
      for (final bytes in [
        Uint8List(0),
        utf8.encode('this is not an image'),
        Uint8List.sublistView(photo, 0, 20),
        cv.imencode('.png', cv.Mat.zeros(50, 50, cv.MatType.CV_8UC1)).$2,
        // Readable, but the sheet is far too small.
        photograph(drawFilledPage(sheet), const Shot(width: 500, height: 660)),
      ]) {
        await expectLater(
          scanner.scan(bytes, template: normalTemplate),
          fails(OmrErrorCode.invalidImage),
        );
      }
    });

    test('markersNotFound', () async {
      final covered = drawFilledPage(sheet);
      cv.rectangle(
        covered,
        cv.Rect(0, 2700, 300, 270),
        cv.Scalar.all(255),
        thickness: -1,
      );
      final empty = cv.Mat.fromScalar(
        1600,
        1200,
        cv.MatType.CV_8UC1,
        cv.Scalar.all(240),
      );
      for (final bytes in [
        photograph(covered),
        cv.imencode('.png', empty).$2,
      ]) {
        await expectLater(
          scanner.scan(bytes, template: normalTemplate),
          fails(OmrErrorCode.markersNotFound),
        );
      }
    });

    test('imageBlurred', () async {
      for (final shot in const [
        Shot(blurMm: 0.6),
        Shot(blurMm: 1),
        Shot(blurMm: 2.5),
        Shot(motionMm: 2.5),
      ]) {
        await expectLater(
          scanner.scan(
            photograph(drawFilledPage(sheet), shot),
            template: normalTemplate,
          ),
          fails(OmrErrorCode.imageBlurred),
        );
      }
    });

    test('wrongTemplate', () async {
      final photo = photograph(drawFilledPage(sheet));
      for (final other in [
        OmrTemplate.standard(questions: 49, sets: 4),
        OmrTemplate.standard(questions: 50, options: 5, sets: 4),
        OmrTemplate.standard(questions: 50, sets: 3),
        denseTemplate,
      ]) {
        await expectLater(
          scanner.scan(photo, template: other),
          fails(OmrErrorCode.wrongTemplate),
        );
      }
      // Without a QR code the bubble positions give it away.
      final unknown = photograph(_withoutQr(drawFilledPage(sheet)));
      await expectLater(
        scanner.scan(unknown, template: denseTemplate),
        fails(OmrErrorCode.wrongTemplate),
      );
    });
  });

  test('a damaged QR code leaves the result unverified', () async {
    final sheet = FilledSheet.random(normalTemplate, seed: 6);
    final result = await scanner.scan(
      photograph(_withoutQr(drawFilledPage(sheet))),
      template: normalTemplate,
    );
    expect(result.testId, isNull);
    expect(result.templateVerified, isFalse);
    expect(result.rollNumber, sheet.roll);

    // With several pages it is not known which one this is.
    final template = OmrTemplate.standard(questions: 200, options: 5);
    final two = FilledSheet.random(template, seed: 6);
    final photo = photograph(_withoutQr(drawFilledPage(two, page: 2)));
    await expectLater(
      scanner.scan(photo, template: template),
      throwsA(isA<OmrException>()),
    );
    final page2 = await scanner.scan(photo, template: template, page: 2);
    expect(page2.answers.last.question, 200);
    expect(page2.answers.last.selected.toSet(), two.answers[200]);
  });

  test('a mirrored photo is rejected', () async {
    final photo = cv.imdecode(
      photograph(drawFilledPage(FilledSheet.random(normalTemplate))),
      cv.IMREAD_GRAYSCALE,
    );
    final (_, mirrored) = cv.imencode('.jpg', cv.flip(photo, 1));
    await expectLater(
      scanner.scan(mirrored, template: normalTemplate),
      throwsA(isA<OmrException>()),
    );
  });

  test('rejects a configuration that makes no sense', () {
    for (final config in const [
      OmrScanConfig(filledAbove: 0.1),
      OmrScanConfig(blankBelow: 0),
      OmrScanConfig(maxBlur: 0),
      OmrScanConfig(minMarkContrast: 2),
      OmrScanConfig(pageImageQuality: 0),
    ]) {
      expect(() => OmrScanner(config: config), throwsArgumentError);
    }
  });
}

cv.Mat _withoutQr(cv.Mat page) => cv.rectangle(
  page,
  cv.Rect(1600, 60, 310, 290),
  cv.Scalar.all(255),
  thickness: -1,
);

/// Mean brightness of a small patch.
double _brightness(cv.Mat image, Offset at) {
  const r = 3;
  var sum = 0;
  for (var y = -r; y <= r; y++) {
    for (var x = -r; x <= r; x++) {
      sum += image.atU8(
        math.min(image.rows - 1, at.dy.floor() + y),
        i1: math.min(image.cols - 1, at.dx.floor() + x),
      );
    }
  }
  return sum / ((2 * r + 1) * (2 * r + 1));
}

/// Inserts a minimal EXIF block with only the orientation tag.
Uint8List _withExifOrientation(Uint8List jpeg, int orientation) {
  final exif = [
    ...ascii.encode('Exif'), 0, 0, //
    ...ascii.encode('MM'), 0, 42, 0, 0, 0, 8, //
    0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, orientation, 0, 0, //
    0, 0, 0, 0,
  ];
  final length = exif.length + 2;
  return Uint8List.fromList([
    ...jpeg.take(2),
    0xff, 0xe1, length >> 8, length & 0xff, ...exif, //
    ...jpeg.skip(2),
  ]);
}
