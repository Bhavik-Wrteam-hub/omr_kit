import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omr_kit/src/scanner/qr_reader.dart';
import 'package:pdf/widgets.dart'
    show Barcode, BarcodeBar, BarcodeQRCorrectionLevel;

/// Codes come from the barcode package, so the decoder is tested against an
/// independent implementation.
List<List<bool>> _encode(String text, BarcodeQRCorrectionLevel level) {
  final modules = [for (var i = 0; i < 33; i++) List.filled(33, false)];
  final elements = Barcode.qrCode(
    typeNumber: 4,
    errorCorrectLevel: level,
  ).makeBytes(utf8.encode(text), width: 33, height: 33);
  for (final e in elements) {
    if (e is! BarcodeBar || !e.black) continue;
    for (var y = e.top.round(); y < (e.top + e.height).round(); y++) {
      for (var x = e.left.round(); x < (e.left + e.width).round(); x++) {
        modules[y][x] = true;
      }
    }
  }
  return modules;
}

void main() {
  final random = math.Random(1);
  String text(int length) => String.fromCharCodes([
    for (var i = 0; i < length; i++) 33 + random.nextInt(90),
  ]);

  test('decodes every error correction level and length', () {
    for (final (level, capacity) in const [
      (BarcodeQRCorrectionLevel.low, 78),
      (BarcodeQRCorrectionLevel.medium, 62),
      (BarcodeQRCorrectionLevel.quartile, 46),
      (BarcodeQRCorrectionLevel.high, 34),
    ]) {
      for (var length = 1; length <= capacity; length++) {
        final value = text(length);
        expect(QrV4Decoder.decode(_encode(value, level)), value);
      }
    }
  });

  test('repairs damage and never returns wrong text', () {
    var repaired = 0;
    for (var run = 0; run < 400; run++) {
      final value = text(50);
      final modules = _encode(value, BarcodeQRCorrectionLevel.medium);
      final damage = run % 60;
      for (var i = 0; i < damage; i++) {
        final row = random.nextInt(33);
        final col = random.nextInt(33);
        modules[row][col] = !modules[row][col];
      }
      final decoded = QrV4Decoder.decode(modules);
      if (decoded == value) repaired++;
      expect(decoded, anyOf(isNull, value), reason: '$damage modules');
      if (damage <= 5) expect(decoded, value, reason: '$damage modules');
    }
    expect(repaired, greaterThan(100));
  });

  test('Reed-Solomon corrects up to half the parity', () {
    for (var errors = 0; errors <= 9; errors++) {
      final block = Uint8List(50);
      final positions = [for (var i = 0; i < 50; i++) i]..shuffle(random);
      for (final p in positions.take(errors)) {
        block[p] = 1 + random.nextInt(255);
      }
      // All zeros is a valid codeword.
      expect(ReedSolomon.correct(block, 18), isTrue);
      expect(block, everyElement(0));
    }
  });
}
