// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;

/// A point in image pixels or page millimetres.
class P {
  const P(this.x, this.y);

  final double x;
  final double y;

  double distanceTo(P o) =>
      math.sqrt((x - o.x) * (x - o.x) + (y - o.y) * (y - o.y));
}

/// A projective transform between two planes.
class Homography {
  const Homography(this.m);

  /// Row-major 3x3 matrix.
  final List<double> m;

  P apply(double x, double y) {
    final w = m[6] * x + m[7] * y + m[8];
    return P(
      (m[0] * x + m[1] * y + m[2]) / w,
      (m[3] * x + m[4] * y + m[5]) / w,
    );
  }

  /// This transform after [first].
  Homography after(Homography first) {
    final a = m;
    final b = first.m;
    return Homography([
      for (var r = 0; r < 3; r++)
        for (var c = 0; c < 3; c++)
          a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c],
    ]);
  }

  /// Least-squares fit from four or more point pairs, or null when the points
  /// are degenerate.
  static Homography? fit(List<P> from, List<P> to) {
    final a = _Normalizer.of(from);
    final b = _Normalizer.of(to);
    if (a == null || b == null) return null;

    // Normal equations of the usual eight-parameter linear system.
    final n = List.generate(8, (_) => List<double>.filled(9, 0));
    void addRow(List<double> row, double rhs) {
      for (var i = 0; i < 8; i++) {
        for (var j = 0; j < 8; j++) {
          n[i][j] += row[i] * row[j];
        }
        n[i][8] += row[i] * rhs;
      }
    }

    for (var i = 0; i < from.length; i++) {
      final p = a.apply(from[i]);
      final q = b.apply(to[i]);
      addRow([p.x, p.y, 1, 0, 0, 0, -q.x * p.x, -q.x * p.y], q.x);
      addRow([0, 0, 0, p.x, p.y, 1, -q.y * p.x, -q.y * p.y], q.y);
    }
    final h = _solve(n);
    if (h == null) return null;
    return b.inverse.after(Homography([...h, 1])).after(a.forward);
  }

  static List<double>? _solve(List<List<double>> m) {
    final n = m.length;
    for (var c = 0; c < n; c++) {
      var pivot = c;
      for (var r = c + 1; r < n; r++) {
        if (m[r][c].abs() > m[pivot][c].abs()) pivot = r;
      }
      if (m[pivot][c].abs() < 1e-12) return null;
      final swap = m[c];
      m[c] = m[pivot];
      m[pivot] = swap;
      for (var r = 0; r < n; r++) {
        if (r == c) continue;
        final f = m[r][c] / m[c][c];
        if (f == 0) continue;
        for (var k = c; k <= n; k++) {
          m[r][k] -= f * m[c][k];
        }
      }
    }
    return [for (var i = 0; i < n; i++) m[i][n] / m[i][i]];
  }
}

/// Moves points to the origin with unit spread, which keeps the fit stable.
class _Normalizer {
  _Normalizer(this.cx, this.cy, this.scale);

  final double cx;
  final double cy;
  final double scale;

  static _Normalizer? of(List<P> points) {
    var x = 0.0;
    var y = 0.0;
    for (final p in points) {
      x += p.x / points.length;
      y += p.y / points.length;
    }
    var spread = 0.0;
    for (final p in points) {
      spread += P(x, y).distanceTo(p) / points.length;
    }
    return spread < 1e-9 ? null : _Normalizer(x, y, 1 / spread);
  }

  P apply(P p) => P((p.x - cx) * scale, (p.y - cy) * scale);

  Homography get forward =>
      Homography([scale, 0, -cx * scale, 0, scale, -cy * scale, 0, 0, 1]);

  Homography get inverse =>
      Homography([1 / scale, 0, cx, 0, 1 / scale, cy, 0, 0, 1]);
}
