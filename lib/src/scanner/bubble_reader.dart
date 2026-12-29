// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;

import '../layout/sheet_layout.dart';
import '../models/omr_result.dart';
import 'bubble_alignment.dart';
import 'flat_page.dart';
import 'omr_scan_config.dart';

/// What was measured at one printed bubble.
class BubbleMeasurement {
  BubbleMeasurement(this.spot, this.x, this.y, this.darkness, this.visible);

  final BubbleSpot spot;

  /// Where the bubble really is on the straightened page, in millimetres.
  final double x;
  final double y;

  /// Mean darkness inside the bubble: 0 is paper, 1 is black print.
  final double darkness;

  /// Whether the printed outline could be seen.
  final bool visible;
}

/// Measurements of a whole page.
class PageMeasurements {
  PageMeasurements(this.groups, this.outlineShare);

  /// In the order of [PageLayout.groups].
  final List<List<BubbleMeasurement>> groups;

  /// Share of expected bubble outlines that were found on the page.
  final double outlineShare;
}

/// Finds every bubble of [layout] on [page] and measures how dark it is.
PageMeasurements measureBubbles(FlatPage page, PageLayout layout) {
  final groups = layout.groups.toList();
  final alignment = alignBubbles(page, layout);

  final spots = [for (final g in groups) ...g];
  final probes = [for (final s in spots) RingProbe.of(s.diameter)];
  final places = [for (final s in spots) alignment[s]!];
  double centreX(int i) => (spots[i].x + places[i].dx) * FlatPage.scale;
  double centreY(int i) => (spots[i].y + places[i].dy) * FlatPage.scale;
  double mean(List<(double, double)> points, int i, {double limit = 1}) =>
      meanDarkness(page, points, centreX(i), centreY(i), limit: limit);

  final outline = [
    for (var i = 0; i < spots.length; i++) mean(probes[i].outline, i),
  ];
  final typicalOutline = median(outline);

  // A mark has to cover the bubble. Without a limit, half a bubble in black
  // ink would count as much as a whole one on a sheet filled with pencil.
  final inside = [
    for (var i = 0; i < spots.length; i++) mean(probes[i].inside, i),
  ];
  final marked = _markThreshold(inside);
  final ink = median([
    for (var i = 0; i < spots.length; i++)
      if (inside[i] >= marked)
        quantile([
          for (final (dx, dy) in probes[i].inside)
            page.at((centreX(i) + dx).floor(), (centreY(i) + dy).floor()),
        ], 0.75),
  ]);

  var found = 0;
  final flat = <BubbleMeasurement>[];
  for (var i = 0; i < spots.length; i++) {
    final around = mean(probes[i].around, i);
    final reliable = places[i].reliable;
    if (reliable && outline[i] - around >= 0.12) found++;
    flat.add(
      BubbleMeasurement(
        spots[i],
        spots[i].x + places[i].dx,
        spots[i].y + places[i].dy,
        mean(probes[i].inside, i, limit: ink),
        // No outline means glare or something lying on the sheet. Ink all
        // around means that the outline cannot be told apart.
        reliable && outline[i] >= typicalOutline * 0.4 && around <= 0.6,
      ),
    );
  }
  var next = 0;
  return PageMeasurements([
    for (final g in groups) [for (var i = 0; i < g.length; i++) flat[next++]],
  ], found / spots.length);
}

/// Typical darkness of an empty bubble among [values].
///
/// At least half of all bubbles are empty on any plausible sheet. The cap stops
/// an all-filled sheet from redefining what empty means.
double _emptyLevel(List<double> values) =>
    math.min(quantile(values, 0.25), 0.2);

/// Bubbles at least this dark look like marks, judged by the darkest ones.
double _markThreshold(List<double> values) {
  final empty = _emptyLevel(values);
  final sorted = [...values]..sort();
  final darkest = median(sorted.sublist(math.max(0, sorted.length - 3)));
  return empty + (darkest - empty) / 2;
}

/// Turns darkness into fill values relative to the sheet, and decides which
/// bubbles are filled.
class FillScale {
  FillScale._(this.empty, this.full, this.config);

  /// Typical darkness of an empty bubble. Not zero because of its label.
  final double empty;

  /// Typical darkness of a filled bubble on this sheet.
  final double full;
  final OmrScanConfig config;

  factory FillScale.of(PageMeasurements page, OmrScanConfig config) {
    final values = [
      for (final g in page.groups)
        for (final b in g)
          if (b.visible) b.darkness,
    ];
    if (values.isEmpty) return FillScale._(0, config.minMarkContrast, config);
    final empty = _emptyLevel(values);
    final threshold = _markThreshold(values);
    final marks = [
      for (final v in values)
        if (v >= threshold) v,
    ];
    final full = marks.isEmpty ? 0.0 : median(marks);
    return FillScale._(
      empty,
      math.max(full, empty + config.minMarkContrast),
      config,
    );
  }

  double fill(double darkness) =>
      ((darkness - empty) / (full - empty)).clamp(0.0, 1.0);

  /// Decides on a group of bubbles. Anything between clearly empty and clearly
  /// filled makes the whole group unclear.
  (OmrAnswerStatus, List<int>, double) decide(List<BubbleMeasurement> group) {
    final filled = <int>[];
    var unclear = false;
    var confidence = 1.0;
    final middle = (config.blankBelow + config.filledAbove) / 2;
    for (var i = 0; i < group.length; i++) {
      final value = fill(group[i].darkness);
      if (!group[i].visible) {
        unclear = true;
        confidence = 0;
        continue;
      }
      if (value >= config.filledAbove) {
        filled.add(i);
      } else if (value > config.blankBelow) {
        unclear = true;
      }
      final margin = value >= middle
          ? (value - middle) / (1 - middle)
          : (middle - value) / middle;
      confidence = math.min(confidence, margin);
    }
    final status = unclear
        ? OmrAnswerStatus.unclear
        : switch (filled.length) {
            0 => OmrAnswerStatus.blank,
            1 => OmrAnswerStatus.filled,
            _ => OmrAnswerStatus.multiple,
          };
    return (status, List.unmodifiable(filled), confidence);
  }
}
