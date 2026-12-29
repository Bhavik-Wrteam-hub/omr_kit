// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;

import 'package:dartcv4/dartcv.dart' as cv;

import '../layout/sheet_layout.dart';
import 'geometry.dart';

/// Finds the four corner markers and returns the transform from page
/// millimetres to pixels of [gray], or null when they are not all visible.
Homography? findSheet(cv.Mat gray) {
  final longSide = math.max(gray.cols, gray.rows);
  final factor = math.max(1.0, longSide / 1600);
  var work = gray;
  if (factor > 1) {
    work = cv.resize(gray, (
      (gray.cols / factor).round(),
      (gray.rows / factor).round(),
    ), interpolation: cv.INTER_AREA);
  }
  work = cv.gaussianBlur(work, (3, 3), 0);

  // Different window sizes cope with different sheet sizes and lighting.
  for (final (block, offset) in const [(121, 12.0), (61, 8.0), (251, 18.0)]) {
    final ink = cv.adaptiveThreshold(
      work,
      255,
      cv.ADAPTIVE_THRESH_MEAN_C,
      cv.THRESH_BINARY_INV,
      block,
      offset,
    );
    final quads = _bestCombination(_candidates(ink));
    if (quads != null) {
      return _refine(gray, quads, gray.cols / work.cols, gray.rows / work.rows);
    }
  }
  return null;
}

/// Corner offsets of a marker from its centre, in millimetres.
const List<(double, double)> _corners = [
  (-SheetMetrics.markerSize / 2, -SheetMetrics.markerSize / 2),
  (SheetMetrics.markerSize / 2, -SheetMetrics.markerSize / 2),
  (SheetMetrics.markerSize / 2, SheetMetrics.markerSize / 2),
  (-SheetMetrics.markerSize / 2, SheetMetrics.markerSize / 2),
];

class _Marker {
  _Marker(this.corners, this.hollow)
    : center = _diagonalCrossing(corners),
      side =
          [
            for (var i = 0; i < 4; i++)
              corners[i].distanceTo(corners[(i + 1) % 4]),
          ].reduce((a, b) => a + b) /
          4;

  final List<P> corners;
  final bool hollow;

  /// The crossing of the diagonals stays the centre under perspective.
  final P center;
  final double side;

  static P _diagonalCrossing(List<P> c) {
    final d1x = c[2].x - c[0].x;
    final d1y = c[2].y - c[0].y;
    final d2x = c[3].x - c[1].x;
    final d2y = c[3].y - c[1].y;
    final det = d1x * d2y - d1y * d2x;
    final t = ((c[1].x - c[0].x) * d2y - (c[1].y - c[0].y) * d2x) / det;
    return P(c[0].x + t * d1x, c[0].y + t * d1y);
  }
}

List<_Marker> _candidates(cv.Mat ink) {
  final (contours, hierarchy) = cv.findContours(
    ink,
    cv.RETR_CCOMP,
    cv.CHAIN_APPROX_SIMPLE,
  );
  final result = <_Marker>[];
  const minSide = 9.0;
  final maxSide = math.max(ink.cols, ink.rows) / 12;
  for (var i = 0; i < contours.length; i++) {
    final links = hierarchy[i];
    if (links.val4 >= 0) continue; // A hole, not an outline.
    final contour = contours[i];
    final area = cv.contourArea(contour);
    if (area < minSide * minSide * 0.6 || area > maxSide * maxSide) continue;
    final outline = cv.approxPolyDP(
      contour,
      cv.arcLength(contour, true) * 0.05,
      true,
    );
    if (outline.length != 4) continue;
    final corners = [
      for (final p in outline) P(p.x.toDouble(), p.y.toDouble()),
    ];
    final sides = [
      for (var k = 0; k < 4; k++) corners[k].distanceTo(corners[(k + 1) % 4]),
    ];
    final shortest = sides.reduce(math.min);
    final longest = sides.reduce(math.max);
    if (shortest < minSide || longest > shortest * 3) continue;
    if (!_isConvex(corners)) continue;
    // A real square is filled out by its outline, a random blob is not.
    if ((area / _quadArea(corners) - 1).abs() > 0.2) continue;

    var hole = 0.0;
    P? holeCenter;
    for (var child = links.val3; child >= 0; child = hierarchy[child].val1) {
      final childArea = cv.contourArea(contours[child]);
      if (childArea > hole) {
        hole = childArea;
        final box = cv.boundingRect(contours[child]);
        holeCenter = P(
          box.x + (box.width - 1) / 2,
          box.y + (box.height - 1) / 2,
        );
      }
    }
    final ratio = hole / area;
    if (ratio < 0.03) {
      result.add(_Marker(corners, false));
    } else if (ratio > 0.07 && ratio < 0.42) {
      final marker = _Marker(corners, true);
      if (holeCenter!.distanceTo(marker.center) < marker.side * 0.2) {
        result.add(marker);
      }
    }
  }
  return result;
}

double _quadArea(List<P> c) {
  var sum = 0.0;
  for (var i = 0; i < c.length; i++) {
    final a = c[i];
    final b = c[(i + 1) % c.length];
    sum += a.x * b.y - b.x * a.y;
  }
  return sum.abs() / 2;
}

bool _isConvex(List<P> c) {
  var sign = 0;
  for (var i = 0; i < c.length; i++) {
    final a = c[i];
    final b = c[(i + 1) % c.length];
    final d = c[(i + 2) % c.length];
    final cross = (b.x - a.x) * (d.y - b.y) - (b.y - a.y) * (d.x - b.x);
    final s = cross > 0 ? 1 : -1;
    if (sign == 0) sign = s;
    if (s != sign) return false;
  }
  return true;
}

/// Picks one solid and three hollow markers that look like one sheet, in the
/// order top left, top right, bottom right, bottom left.
///
/// Any four points can be mapped to the marker centres. What tells a real
/// sheet apart is that the same mapping must also predict the size and
/// direction of all four squares.
List<_Marker>? _bestCombination(List<_Marker> all) {
  final hollow = all.where((m) => m.hollow).toList()
    ..sort((a, b) => b.side.compareTo(a.side));
  if (hollow.length > 16) hollow.length = 16;
  if (hollow.length < 3) return null;
  // Dark blobs around the sheet are common, hollow squares are not. So look
  // for solid squares that are about as large as the hollow ones.
  final typical = hollow[hollow.length ~/ 2].side;
  double misfit(_Marker m) => math.log(m.side / typical).abs();
  final solid = all.where((m) => !m.hollow).toList()
    ..sort((a, b) => misfit(a).compareTo(misfit(b)));
  if (solid.length > 60) solid.length = 60;
  List<_Marker>? best;
  var bestError = 0.16;
  for (var a = 0; a < hollow.length; a++) {
    for (var b = a + 1; b < hollow.length; b++) {
      for (var c = b + 1; c < hollow.length; c++) {
        final three = [hollow[a], hollow[b], hollow[c]];
        for (final s in solid) {
          final sizes = [s.side, for (final m in three) m.side];
          if (sizes.reduce(math.max) > sizes.reduce(math.min) * 4) continue;
          final ordered = _clockwiseFrom(s, three);
          if (ordered == null) continue;
          final error = _shapeError(ordered);
          if (error < bestError) {
            bestError = error;
            best = ordered;
          }
        }
      }
    }
  }
  return best;
}

List<_Marker>? _clockwiseFrom(_Marker first, List<_Marker> others) {
  final all = [first, ...others];
  final cx = all.fold(0.0, (s, m) => s + m.center.x) / 4;
  final cy = all.fold(0.0, (s, m) => s + m.center.y) / 4;
  double angle(_Marker m) => math.atan2(m.center.y - cy, m.center.x - cx);
  all.sort((a, b) => angle(a).compareTo(angle(b)));
  if (!_isConvex([for (final m in all) m.center])) return null;
  final start = all.indexOf(first);
  return [for (var i = 0; i < 4; i++) all[(start + i) % 4]];
}

double _shapeError(List<_Marker> markers) {
  final h = Homography.fit(
    [for (final (x, y) in SheetMetrics.markers) P(x, y)],
    [for (final m in markers) m.center],
  );
  if (h == null) return double.infinity;
  var worst = 0.0;
  for (var i = 0; i < 4; i++) {
    final matched = _matchCorners(h, i, markers[i]);
    var error = 0.0;
    for (final (page, corner) in matched) {
      error += h.apply(page.x, page.y).distanceTo(corner) / 4;
    }
    worst = math.max(worst, error / markers[i].side);
  }
  return worst;
}

/// Pairs each page corner of marker [index] with the detected corner nearest
/// to where [h] puts it.
List<(P, P)> _matchCorners(Homography h, int index, _Marker marker) {
  final (cx, cy) = SheetMetrics.markers[index];
  return [
    for (final (dx, dy) in _corners)
      () {
        final predicted = h.apply(cx + dx, cy + dy);
        final nearest = marker.corners.reduce(
          (a, b) => a.distanceTo(predicted) <= b.distanceTo(predicted) ? a : b,
        );
        return (P(cx + dx, cy + dy), nearest);
      }(),
  ];
}

/// Refits the transform to all 16 marker corners at full resolution.
Homography? _refine(
  cv.Mat gray,
  List<_Marker> markers,
  double scaleX,
  double scaleY,
) {
  final coarse = Homography.fit(
    [for (final (x, y) in SheetMetrics.markers) P(x, y)],
    [for (final m in markers) m.center],
  );
  if (coarse == null) return null;
  final page = <P>[];
  final image = <P>[];
  for (var i = 0; i < 4; i++) {
    final matched = _matchCorners(coarse, i, markers[i]);
    final start = [
      for (final (_, p) in matched)
        P((p.x + 0.5) * scaleX - 0.5, (p.y + 0.5) * scaleY - 0.5),
    ];
    final window = math.max(3, (markers[i].side * scaleX * 0.12).round());
    final refined = cv.cornerSubPix(
      gray,
      cv.VecPoint2f.fromList([for (final p in start) cv.Point2f(p.x, p.y)]),
      (window, window),
      (-1, -1),
      (cv.TERM_COUNT + cv.TERM_EPS, 30, 0.01),
    );
    for (var k = 0; k < 4; k++) {
      final p = P(refined[k].x, refined[k].y);
      page.add(matched[k].$1);
      image.add(p.distanceTo(start[k]) <= window * 1.5 ? p : start[k]);
    }
  }
  return Homography.fit(page, image);
}
