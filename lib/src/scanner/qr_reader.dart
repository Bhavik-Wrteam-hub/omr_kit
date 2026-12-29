// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../layout/sheet_layout.dart';
import 'flat_page.dart';
import 'geometry.dart';

/// Reads the sheet's QR code from a straightened page.
///
/// The position, size and version of the code are known, so no detector is
/// needed. That keeps apps free of OpenCV's optional `objdetect` module, which
/// each app would otherwise have to enable in its own pubspec.
String? readSheetQr(FlatPage page) {
  const n = SheetMetrics.qrModules;
  const module = SheetMetrics.qrSize / n;
  P ideal(double col, double row) =>
      P(SheetMetrics.qrLeft + col * module, SheetMetrics.qrTop + row * module);

  // Curled paper moves and stretches the code. Locate its three finder
  // patterns and the alignment pattern one by one, and fit the grid to them.
  const far = n - 3.5;
  final modules = [const P(3.5, 3.5), const P(far, 3.5), const P(3.5, far)];
  final places = [
    for (final m in modules)
      _locate(page, _finder, ideal(m.x, m.y), range: 6, module: module),
  ];
  final expected = P(
    // The fourth corner of the parallelogram, moved in to the pattern.
    places[0].x +
        (places[1].x - places[0].x + places[2].x - places[0].x) *
            (_alignmentCenter - 3.5) /
            (far - 3.5),
    places[0].y +
        (places[1].y - places[0].y + places[2].y - places[0].y) *
            (_alignmentCenter - 3.5) /
            (far - 3.5),
  );
  modules.add(const P(_alignmentCenter, _alignmentCenter));
  places.add(_locate(page, _alignment, expected, range: 1, module: module));
  final grid = Homography.fit(modules, places);
  if (grid == null) return null;

  final values = Float64List(n * n);
  for (var row = 0; row < n; row++) {
    for (var col = 0; col < n; col++) {
      var sum = 0.0;
      for (final oy in const [0.3, 0.5, 0.7]) {
        for (final ox in const [0.3, 0.5, 0.7]) {
          final p = grid.apply(col + ox, row + oy);
          sum += page.atMm(p.x, p.y);
        }
      }
      values[row * n + col] = sum / 9;
    }
  }

  // Blur mixes each module with its neighbours, so try to undo that too.
  for (final sharpen in const [0.0, 0.8, 1.6]) {
    final sharp = _sharpened(values, sharpen);
    for (final threshold in const [0.5, 0.4, 0.6]) {
      final text = QrV4Decoder.decode([
        for (var row = 0; row < n; row++)
          [for (var col = 0; col < n; col++) sharp[row * n + col] > threshold],
      ]);
      if (text != null) return text;
    }
  }
  return null;
}

const double _alignmentCenter = SheetMetrics.qrModules - 6.5;

/// Module offsets from the centre of a pattern, and whether they are dark.
typedef _Pattern = List<(int, int, bool)>;

/// Square rings around a centre: dark where [isDark] says so for the ring.
_Pattern _rings(int size, bool Function(int ring) isDark) => [
  for (var y = -size; y <= size; y++)
    for (var x = -size; x <= size; x++)
      (x, y, isDark(math.max(x.abs(), y.abs()))),
];

final _Pattern _finder = _rings(4, (ring) => ring <= 1 || ring == 3);
final _Pattern _alignment = _rings(2, (ring) => ring != 1);

/// The position near [start] where [pattern] fits best.
P _locate(
  FlatPage page,
  _Pattern pattern,
  P start, {
  required double range,
  required double module,
}) {
  var best = start;
  void search(double range, double step) {
    final center = best;
    var bestScore = double.negativeInfinity;
    final steps = (range / step).round();
    for (var row = -steps; row <= steps; row++) {
      for (var col = -steps; col <= steps; col++) {
        final x = center.x + col * step;
        final y = center.y + row * step;
        var dark = 0.0;
        var light = 0.0;
        for (final (dx, dy, isDark) in pattern) {
          final v = page.atMm(x + dx * module, y + dy * module);
          isDark ? dark += v : light += v;
        }
        // Prefer the expected position when nothing else decides.
        final score = dark - light - 0.01 * (col * col + row * row) / steps;
        if (score > bestScore) {
          bestScore = score;
          best = P(x, y);
        }
      }
    }
  }

  search(range, 0.25);
  search(0.25, 0.0625);
  return best;
}

Float64List _sharpened(Float64List values, double amount) {
  if (amount == 0) return values;
  const n = SheetMetrics.qrModules;
  double at(int row, int col) =>
      row < 0 || col < 0 || row >= n || col >= n ? 0 : values[row * n + col];
  return Float64List.fromList([
    for (var row = 0; row < n; row++)
      for (var col = 0; col < n; col++)
        at(row, col) * (1 + amount) -
            amount *
                (at(row - 1, col) +
                    at(row + 1, col) +
                    at(row, col - 1) +
                    at(row, col + 1)) /
                4,
  ]);
}

/// Decoder for QR version 4 with byte content, the only kind the generator
/// prints.
abstract final class QrV4Decoder {
  static const int _n = 33;

  /// Block count, codewords per block and data codewords per block, by the
  /// error correction bits of the format information.
  static const Map<int, (int, int, int)> _blocks = {
    1: (1, 100, 80), // L
    0: (2, 50, 32), // M
    3: (2, 50, 24), // Q
    2: (4, 25, 9), // H
  };

  /// Returns the text, or null when there are too many errors.
  static String? decode(List<List<bool>> m) {
    final format = _readFormat(m);
    if (format == null) return null;
    final (blocks, total, data) = _blocks[format >> 3]!;
    final stream = _codewords(m, format & 7);

    final bytes = <int>[];
    for (var b = 0; b < blocks; b++) {
      // Codewords of the blocks are interleaved.
      final block = Uint8List.fromList([
        for (var i = 0; i < total; i++) stream[i * blocks + b],
      ]);
      if (!ReedSolomon.correct(block, total - data)) return null;
      bytes.addAll(block.take(data));
    }
    return _readSegments(bytes);
  }

  static int? _readFormat(List<List<bool>> m) {
    // Both copies, most significant bit first.
    const first = [
      (8, 0), (8, 1), (8, 2), (8, 3), (8, 4), (8, 5), (8, 7), (8, 8), //
      (7, 8), (5, 8), (4, 8), (3, 8), (2, 8), (1, 8), (0, 8),
    ];
    final second = [
      for (var i = 0; i < 7; i++) (_n - 1 - i, 8),
      for (var i = 0; i < 8; i++) (8, _n - 8 + i),
    ];
    int? best;
    var bestDistance = 4; // The code corrects up to three wrong bits.
    for (final cells in [first, second]) {
      var bits = 0;
      for (final (row, col) in cells) {
        bits = bits << 1 | (m[row][col] ? 1 : 0);
      }
      for (var value = 0; value < 32; value++) {
        final distance = _bitCount(bits ^ _formatCode(value));
        if (distance < bestDistance) {
          bestDistance = distance;
          best = value;
        }
      }
    }
    return best;
  }

  static int _formatCode(int value) {
    var rest = value << 10;
    for (var bit = 14; bit >= 10; bit--) {
      if (rest & (1 << bit) != 0) rest ^= 0x537 << (bit - 10);
    }
    return (value << 10 | rest) ^ 0x5412;
  }

  static int _bitCount(int v) {
    var count = 0;
    for (; v != 0; v &= v - 1) {
      count++;
    }
    return count;
  }

  static bool _isFunction(int row, int col) =>
      (row < 9 && col < 9) ||
      (row < 9 && col >= _n - 8) ||
      (row >= _n - 8 && col < 9) ||
      row == 6 ||
      col == 6 ||
      (row >= 24 && row <= 28 && col >= 24 && col <= 28);

  static bool _mask(int id, int r, int c) => switch (id) {
    0 => (r + c).isEven,
    1 => r.isEven,
    2 => c % 3 == 0,
    3 => (r + c) % 3 == 0,
    4 => (r ~/ 2 + c ~/ 3).isEven,
    5 => r * c % 2 + r * c % 3 == 0,
    6 => (r * c % 2 + r * c % 3).isEven,
    _ => ((r + c) % 2 + r * c % 3).isEven,
  };

  static Uint8List _codewords(List<List<bool>> m, int mask) {
    final result = Uint8List(100);
    var bit = 0;
    var up = true;
    for (var right = _n - 1; right > 0; right -= 2) {
      if (right == 6) right--; // Skip the vertical timing pattern.
      for (var i = 0; i < _n; i++) {
        final row = up ? _n - 1 - i : i;
        for (final col in [right, right - 1]) {
          if (_isFunction(row, col) || bit >= 800) continue;
          if (m[row][col] != _mask(mask, row, col)) {
            result[bit >> 3] |= 0x80 >> (bit & 7);
          }
          bit++;
        }
      }
      up = !up;
    }
    return result;
  }

  static String? _readSegments(List<int> bytes) {
    var at = 0;
    int read(int count) {
      var value = 0;
      for (var i = 0; i < count; i++, at++) {
        value = value << 1 | (bytes[at >> 3] >> (7 - (at & 7)) & 1);
      }
      return value;
    }

    final content = <int>[];
    while (bytes.length * 8 - at >= 12) {
      final mode = read(4);
      if (mode == 0) break;
      if (mode != 4) return null; // Not byte content, so not one of ours.
      final length = read(8);
      if (bytes.length * 8 - at < length * 8) return null;
      for (var i = 0; i < length; i++) {
        content.add(read(8));
      }
    }
    try {
      return utf8.decode(content);
    } on FormatException {
      return null;
    }
  }
}

/// Reed-Solomon error correction over GF(256) as used by QR codes.
abstract final class ReedSolomon {
  static final Uint8List _exp = Uint8List(512);
  static final Uint8List _log = () {
    final log = Uint8List(256);
    var x = 1;
    for (var i = 0; i < 255; i++) {
      _exp[i] = _exp[i + 255] = x;
      log[x] = i;
      x <<= 1;
      if (x > 255) x ^= 0x11d;
    }
    return log;
  }();

  static int _mul(int a, int b) =>
      a == 0 || b == 0 ? 0 : _exp[_log[a] + _log[b]];

  static int _div(int a, int b) => a == 0 ? 0 : _exp[_log[a] + 255 - _log[b]];

  /// Corrects [block] in place. Returns false when it cannot be repaired.
  static bool correct(Uint8List block, int parity) {
    _log[1]; // Builds the tables before _exp is read.
    final syndromes = _syndromes(block, parity);
    if (syndromes.every((s) => s == 0)) return true;

    // Berlekamp-Massey; polynomials are stored lowest power first.
    var locator = [1];
    var previous = [1];
    var length = 0;
    var gap = 1;
    var scale = 1;
    for (var n = 0; n < parity; n++) {
      var delta = syndromes[n];
      for (var i = 1; i <= length && i < locator.length; i++) {
        delta ^= _mul(locator[i], syndromes[n - i]);
      }
      if (delta == 0) {
        gap++;
        continue;
      }
      final factor = _div(delta, scale);
      final next = [
        for (
          var i = 0;
          i < math.max(locator.length, previous.length + gap);
          i++
        )
          (i < locator.length ? locator[i] : 0) ^
              (i >= gap && i - gap < previous.length
                  ? _mul(factor, previous[i - gap])
                  : 0),
      ];
      if (2 * length <= n) {
        previous = locator;
        length = n + 1 - length;
        scale = delta;
        gap = 1;
      } else {
        gap++;
      }
      locator = next;
    }
    if (length * 2 > parity) return false;

    final positions = <int>[];
    for (var i = 0; i < block.length; i++) {
      if (_evaluate(locator, _exp[(255 - i) % 255]) == 0) positions.add(i);
    }
    if (positions.length != length) return false;

    final evaluator = [
      for (var i = 0; i < parity; i++)
        () {
          var sum = 0;
          for (var j = 0; j <= i && j < locator.length; j++) {
            sum ^= _mul(locator[j], syndromes[i - j]);
          }
          return sum;
        }(),
    ];
    for (final p in positions) {
      final inverse = _exp[(255 - p) % 255];
      var derivative = 0;
      var power = 1;
      for (var i = 1; i < locator.length; i += 2) {
        derivative ^= _mul(locator[i], power);
        power = _mul(power, _mul(inverse, inverse));
      }
      if (derivative == 0) return false;
      final value = _mul(
        _exp[p % 255],
        _div(_evaluate(evaluator, inverse), derivative),
      );
      block[block.length - 1 - p] ^= value;
    }
    return _syndromes(block, parity).every((s) => s == 0);
  }

  static List<int> _syndromes(Uint8List block, int parity) => [
    for (var i = 0; i < parity; i++)
      block.fold(0, (sum, byte) => _mul(sum, _exp[i]) ^ byte),
  ];

  static int _evaluate(List<int> polynomial, int x) {
    var result = 0;
    for (var i = polynomial.length - 1; i >= 0; i--) {
      result = _mul(result, x) ^ polynomial[i];
    }
    return result;
  }
}
