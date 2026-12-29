// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dartcv4/dartcv.dart' as cv;

import '../layout/sheet_layout.dart';
import 'flat_page.dart';

/// Where a bubble was found relative to its ideal position, in millimetres.
class Placement {
  const Placement(this.dx, this.dy, this.reliable);

  final double dx;
  final double dy;

  /// False when the printed structure around the bubble does not fit, so it
  /// may be the wrong bubble.
  final bool reliable;
}

/// Sample positions, in pixels, for one bubble size.
class RingProbe {
  RingProbe._(double diameter)
    : outline = _circle(diameter / 2 * FlatPage.scale, 28),
      around = _circle((diameter / 2 + 0.55) * FlatPage.scale, 28),
      inside = _disc(diameter / 2 * 0.82 * FlatPage.scale),
      outlineSteps = _steps(diameter / 2 * FlatPage.scale),
      aroundSteps = _steps((diameter / 2 + 0.55) * FlatPage.scale);

  static final Map<double, RingProbe> _cache = {};

  factory RingProbe.of(double diameter) =>
      _cache.putIfAbsent(diameter, () => RingProbe._(diameter));

  /// On the printed outline.
  final List<(double, double)> outline;

  /// On the paper just outside of the outline.
  final List<(double, double)> around;

  /// The part of the bubble that a mark should cover.
  final List<(double, double)> inside;

  /// Sixteen points of [outline] and [around] as index offsets.
  final Int32List outlineSteps;
  final Int32List aroundSteps;

  static List<(double, double)> _circle(double radius, int count) => [
    for (var i = 0; i < count; i++)
      (
        radius * math.cos(2 * math.pi * i / count),
        radius * math.sin(2 * math.pi * i / count),
      ),
  ];

  static Int32List _steps(double radius) => Int32List.fromList([
    for (final (x, y) in _circle(radius, 16))
      y.round() * FlatPage.width + x.round(),
  ]);

  static List<(double, double)> _disc(double radius) => [
    for (var y = -radius.floor(); y <= radius; y++)
      for (var x = -radius.floor(); x <= radius; x++)
        if (x * x + y * y <= radius * radius) (x.toDouble(), y.toDouble()),
  ];
}

/// Mean darkness of [points] around a centre. No pixel counts for more than
/// [limit].
double meanDarkness(
  FlatPage page,
  List<(double, double)> points,
  double cx,
  double cy, {
  double limit = 1,
}) {
  var sum = 0.0;
  for (final (dx, dy) in points) {
    sum += math.min(page.at((cx + dx).floor(), (cy + dy).floor()), limit);
  }
  return sum / points.length;
}

/// Finds every bubble of [layout] on a page that may be curled.
///
/// The corner markers only fix a flat sheet. Curled paper moves the middle of
/// the page by several millimetres, up to a whole row. Looking around each
/// bubble alone would then lock on to its neighbour and report a wrong answer
/// with full confidence.
///
/// So each block of bubbles is followed as a whole, row by row along a smooth
/// path. Its printed structure makes the position unique: rows and columns
/// end, and every fifth question is followed by a gap.
Map<BubbleSpot, Placement> alignBubbles(FlatPage page, PageLayout layout) {
  final blocks = _blocksOf(layout);
  final search = _Search(page);
  final result = Map<BubbleSpot, Placement>.identity();
  final contrasts = <double>[];
  final placed = <(_Block, List<(double, double)>)>[];
  for (final block in blocks) {
    final path = search.follow(block);
    final exact = search.refine(block, path);
    placed.add((block, exact));
    for (var i = 0; i < block.spots.length; i++) {
      contrasts.add(search.contrast(block.spots[i], exact[i]));
    }
  }
  final typical = median(contrasts);
  final anchored = [
    for (final (block, exact) in placed)
      search.anchoredRows(block, exact, typical),
  ];
  // When most of the page does not fit, the rest only fits by accident.
  final rows = [for (final a in anchored) ...a];
  final usable = rows.where((r) => r).length >= rows.length * 0.6;
  for (var b = 0; b < placed.length; b++) {
    final (block, exact) = placed[b];
    final reliable = anchored[b];
    final width = block.rows.first.length;
    for (var i = 0; i < block.spots.length; i++) {
      final (dx, dy) = exact[i];
      // At the edge of the search range the real position may be outside it.
      final inRange =
          math.max(dx.abs(), dy.abs()) < _Search.rangeMm - _Search.stepMm;
      result[block.spots[i]] = Placement(
        dx,
        dy,
        usable && reliable[i ~/ width] && inRange,
      );
    }
  }
  return result;
}

/// A lattice of bubbles, plus the empty places right next to it.
class _Block {
  _Block(this.rows, {required bool openLeft, required bool openRight})
    : spots = [for (final r in rows) ...r] {
    final first = rows.first;
    final diameter = first.first.diameter;
    final pitchX = first.length > 1
        ? first[1].x - first[0].x
        : SheetMetrics.pitchXFor(diameter);
    final pitchY = rows.length > 1
        ? rows[1].first.y - rows[0].first.y
        : SheetMetrics.pitchYFor(diameter);
    BubbleSpot moved(BubbleSpot s, double dx, double dy) =>
        BubbleSpot(s.x + dx, s.y + dy, s.diameter);
    left = [
      if (!openLeft)
        for (final r in rows) moved(r.first, -pitchX, 0),
    ];
    right = [
      if (!openRight)
        for (final r in rows) moved(r.last, pitchX, 0),
    ];
    above = [for (final s in rows.first) moved(s, 0, -pitchY)];
    below = [for (final s in rows.last) moved(s, 0, pitchY)];
  }

  final List<List<BubbleSpot>> rows;
  final List<BubbleSpot> spots;

  /// Places without a bubble: one per row beside it, one per column above and
  /// below. Finding an outline there proves that the block is misplaced.
  late final List<BubbleSpot> left;
  late final List<BubbleSpot> right;
  late final List<BubbleSpot> above;
  late final List<BubbleSpot> below;
}

List<_Block> _blocksOf(PageLayout layout) {
  final blocks = <_Block>[];

  // Wide roll number grids are split, because one row bends within itself.
  final digits = layout.rollDigits;
  final parts = (digits.length / 6).ceil();
  for (var part = 0; part < parts; part++) {
    final from = digits.length * part ~/ parts;
    final to = digits.length * (part + 1) ~/ parts;
    blocks.add(
      _Block(
        [
          for (var d = 0; d < 10; d++)
            [for (var column = from; column < to; column++) digits[column][d]],
        ],
        openLeft: part > 0,
        openRight: part < parts - 1,
      ),
    );
  }
  if (layout.sets.isNotEmpty) {
    blocks.add(
      _Block(
        [
          for (final s in layout.sets) [s],
        ],
        openLeft: false,
        openRight: false,
      ),
    );
  }
  var column = <List<BubbleSpot>>[];
  void close() {
    if (column.isEmpty) return;
    blocks.add(_Block(column, openLeft: false, openRight: false));
    column = [];
  }

  for (final row in layout.questions) {
    if (column.isNotEmpty && row.bubbles.first.y < column.last.first.y) close();
    column.add(row.bubbles);
  }
  close();
  return blocks;
}

class _Search {
  _Search(this.page)
    : soft = Uint8List.fromList(cv.gaussianBlur(page.image, (0, 0), 1.6).data);

  static const int _stepPx = 3;
  static const int _steps = 16;
  static const int _side = 2 * _steps + 1;
  static const double stepMm = _stepPx / FlatPage.scale;
  static const double rangeMm = _steps * stepMm;

  final FlatPage page;

  /// Slightly blurred, so that thin outlines are not missed between steps.
  final Uint8List soft;

  /// How well a printed outline fits at every offset around [spot]: dark on
  /// the outline, light just outside of it. That holds for empty and for
  /// filled bubbles.
  Float32List _map(BubbleSpot spot) {
    final probe = RingProbe.of(spot.diameter);
    final outline = probe.outlineSteps;
    final around = probe.aroundSteps;
    final cx = (spot.x * FlatPage.scale).floor();
    final cy = (spot.y * FlatPage.scale).floor();
    final norm = outline.length * (255 - page.black);
    final margin = (spot.radius + 1) * FlatPage.scale;
    final map = Float32List(_side * _side);
    for (var row = 0; row < _side; row++) {
      final y = cy + (row - _steps) * _stepPx;
      if (y < margin || y >= FlatPage.height - margin) continue;
      for (var col = 0; col < _side; col++) {
        final x = cx + (col - _steps) * _stepPx;
        if (x < margin || x >= FlatPage.width - margin) continue;
        final at = y * FlatPage.width + x;
        var sum = 0;
        for (var k = 0; k < outline.length; k++) {
          sum += soft[at + around[k]] - soft[at + outline[k]];
        }
        map[row * _side + col] = sum / norm;
      }
    }
    return map;
  }

  /// The best smooth path through the rows of [block], as one offset per row.
  List<(double, double)> follow(_Block block) {
    final count = block.rows.length;
    final scores = [
      for (final row in block.rows)
        () {
          final sum = Float32List(_side * _side);
          for (final spot in row) {
            _addTo(sum, _widened(_map(spot), 1), 1 / row.length);
          }
          return sum;
        }(),
    ];
    void penalize(int row, List<BubbleSpot> empty) {
      for (final spot in empty) {
        _addTo(
          scores[row],
          _widened(_map(spot), 2),
          -1 / block.rows[row].length,
          true,
        );
      }
    }

    for (var r = 0; r < count; r++) {
      if (block.left.isNotEmpty) penalize(r, [block.left[r]]);
      if (block.right.isNotEmpty) penalize(r, [block.right[r]]);
    }
    penalize(0, block.above);
    penalize(count - 1, block.below);

    // Viterbi: neighbouring rows may differ by two steps at most.
    const reach = 2;
    var total = Float64List(_side * _side);
    for (var k = 0; k < total.length; k++) {
      total[k] = scores[0][k] - _distancePenalty(k);
    }
    final cameFrom = <Int32List>[];
    for (var r = 1; r < count; r++) {
      final next = Float64List(_side * _side);
      final from = Int32List(_side * _side);
      for (var y = 0; y < _side; y++) {
        for (var x = 0; x < _side; x++) {
          var best = double.negativeInfinity;
          var bestAt = 0;
          for (var dy = -reach; dy <= reach; dy++) {
            final py = y + dy;
            if (py < 0 || py >= _side) continue;
            for (var dx = -reach; dx <= reach; dx++) {
              final px = x + dx;
              if (px < 0 || px >= _side) continue;
              final at = py * _side + px;
              final value = total[at] - 0.02 * (dx * dx + dy * dy);
              if (value > best) {
                best = value;
                bestAt = at;
              }
            }
          }
          final k = y * _side + x;
          next[k] = best + scores[r][k] - _distancePenalty(k);
          from[k] = bestAt;
        }
      }
      total = next;
      cameFrom.add(from);
    }
    var at = 0;
    for (var k = 1; k < total.length; k++) {
      if (total[k] > total[at]) at = k;
    }
    final path = <(double, double)>[];
    for (var r = count - 1; r >= 0; r--) {
      path.add((
        (at % _side - _steps) * stepMm,
        (at ~/ _side - _steps) * stepMm,
      ));
      if (r > 0) at = cameFrom[r - 1][at];
    }
    return path.reversed.toList();
  }

  /// The best value within [reach] steps of every offset.
  ///
  /// Curl shifts the two ends of a row by different amounts. Without this
  /// tolerance the ends hardly count, and it is the ends that tell a row from
  /// the same row moved by one bubble.
  static Float32List _widened(Float32List map, int reach) {
    Float32List pass(Float32List from, int stride, int Function(int) position) {
      final to = Float32List(from.length);
      for (var k = 0; k < from.length; k++) {
        final at = position(k);
        var best = from[k];
        for (var d = -reach; d <= reach; d++) {
          if (at + d < 0 || at + d >= _side) continue;
          final v = from[k + d * stride];
          if (v > best) best = v;
        }
        to[k] = best;
      }
      return to;
    }

    return pass(pass(map, 1, (k) => k % _side), _side, (k) => k ~/ _side);
  }

  /// A slight preference for flat paper when there is little to go by.
  static double _distancePenalty(int k) {
    final x = k % _side - _steps;
    final y = k ~/ _side - _steps;
    return 0.03 * (x * x + y * y) / (_steps * _steps);
  }

  static void _addTo(
    Float32List sum,
    Float32List map,
    double weight, [
    bool positiveOnly = false,
  ]) {
    for (var k = 0; k < sum.length; k++) {
      final v = map[k];
      if (positiveOnly && v < 0) continue;
      sum[k] += v * weight;
    }
  }

  /// Exact offsets per bubble of [block], starting from one offset per row.
  ///
  /// Neighbouring bubbles vote together, since sloppy marks would mislead a
  /// single one.
  List<(double, double)> refine(_Block block, List<(double, double)> path) {
    const steps = 7; // Pixels in each direction.
    const side = 2 * steps + 1;
    const reach = 14.0; // Neighbourhood radius in millimetres.
    final spots = block.spots;
    final starts = [
      for (var r = 0; r < block.rows.length; r++)
        for (final _ in block.rows[r]) path[r],
    ];
    final maps = [
      for (var i = 0; i < spots.length; i++)
        () {
          final map = Float64List(side * side);
          for (var k = 0; k < map.length; k++) {
            map[k] = contrast(spots[i], (
              starts[i].$1 + (k % side - steps) / FlatPage.scale,
              starts[i].$2 + (k ~/ side - steps) / FlatPage.scale,
            ));
          }
          return map;
        }(),
    ];
    return [
      for (var i = 0; i < spots.length; i++)
        () {
          final votes = Float64List(side * side);
          for (var j = 0; j < spots.length; j++) {
            final dx = spots[j].x - spots[i].x;
            final dy = spots[j].y - spots[i].y;
            if (dx * dx + dy * dy > reach * reach) continue;
            for (var k = 0; k < votes.length; k++) {
              votes[k] += maps[j][k];
            }
          }
          var at = votes.length ~/ 2;
          for (var k = 0; k < votes.length; k++) {
            if (votes[k] > votes[at]) at = k;
          }
          return (
            starts[i].$1 + (at % side - steps) / FlatPage.scale,
            starts[i].$2 + (at ~/ side - steps) / FlatPage.scale,
          );
        }(),
    ];
  }

  /// How clearly an outline shows at [spot] moved by [offset] millimetres.
  double contrast(BubbleSpot spot, (double, double) offset) {
    final probe = RingProbe.of(spot.diameter);
    final x = (spot.x + offset.$1) * FlatPage.scale;
    final y = (spot.y + offset.$2) * FlatPage.scale;
    return meanDarkness(page, probe.outline, x, y) -
        meanDarkness(page, probe.around, x, y);
  }

  /// Like [contrast], but tolerates that curled paper is stretched a little
  /// between a bubble and its neighbour.
  double _bestContrast(BubbleSpot spot, (double, double) offset) {
    var best = 0.0;
    for (var dy = -0.75; dy <= 0.75; dy += 0.25) {
      for (var dx = -0.75; dx <= 0.75; dx += 0.25) {
        best = math.max(best, contrast(spot, (offset.$1 + dx, offset.$2 + dy)));
      }
    }
    return best;
  }

  /// Tells for every row of [block] whether it is certain to be that row.
  ///
  /// The first and last row are recognised by the empty paper beyond them. Any
  /// other row is only certain when an unbroken chain of matching rows leads
  /// to one of these ends. Without that, the rows behind a gap could be off by
  /// one and give wrong answers.
  List<bool> anchoredRows(
    _Block block,
    List<(double, double)> exact,
    double typical,
  ) {
    final count = block.rows.length;
    final width = block.rows.first.length;
    final limit = math.max(typical * 0.5, 0.08);
    bool hasOutlines(List<BubbleSpot> places, int Function(int i) neighbour) =>
        places.isNotEmpty &&
        median([
              for (var i = 0; i < places.length; i++)
                _bestContrast(places[i], exact[neighbour(i)]),
            ]) >=
            limit;

    final result = List<bool>.filled(count, false);
    if (hasOutlines(block.left, (i) => i * width) ||
        hasOutlines(block.right, (i) => i * width + width - 1)) {
      return result;
    }
    // Where a grid was split, only its outer side can be checked. There the
    // outermost column has to be present, or the part slid sideways.
    bool columnMatches(int column) =>
        median([
          for (var r = 0; r < count; r++)
            contrast(
              block.spots[r * width + column],
              exact[r * width + column],
            ),
        ]) >=
        limit;
    final anchored =
        (block.left.isNotEmpty && columnMatches(0)) ||
        (block.right.isNotEmpty && columnMatches(width - 1));
    if (!anchored) return result;

    final matches = [
      for (var r = 0; r < count; r++)
        median([
              for (var i = r * width; i < (r + 1) * width; i++)
                contrast(block.spots[i], exact[i]),
            ]) >=
            limit,
    ];
    if (!hasOutlines(block.above, (i) => i)) {
      for (var r = 0; r < count && matches[r]; r++) {
        result[r] = true;
      }
    }
    if (!hasOutlines(block.below, (i) => (count - 1) * width + i)) {
      for (var r = count - 1; r >= 0 && matches[r]; r--) {
        result[r] = true;
      }
    }
    return result;
  }
}
