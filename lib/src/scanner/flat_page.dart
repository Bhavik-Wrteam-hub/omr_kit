// Internal to the package, so members are documented only where it helps.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dartcv4/dartcv.dart' as cv;

import '../layout/sheet_layout.dart';
import 'geometry.dart';

/// The sheet seen straight from above, with shadows removed.
class FlatPage {
  FlatPage._(this.image, this.pixels, this.black);

  /// Resolution of the straightened page.
  static const double scale = 8;
  static final int width = (SheetMetrics.pageWidth * scale).round();
  static final int height = (SheetMetrics.pageHeight * scale).round();

  final cv.Mat image;

  /// Row-major grey values of [image].
  final Uint8List pixels;

  /// Grey value of black print on this sheet.
  final double black;

  /// Grey value to darkness: 0 is paper, 1 is black print.
  late final Float64List _darkness = Float64List.fromList([
    for (var v = 0; v < 256; v++) ((255 - v) / (255 - black)).clamp(0.0, 1.2),
  ]);

  /// Darkness at a pixel. Outside the page counts as paper.
  double at(int x, int y) => x < 0 || y < 0 || x >= width || y >= height
      ? 0
      : _darkness[pixels[y * width + x]];

  /// Darkness at a position in millimetres.
  double atMm(double x, double y) =>
      at((x * scale).floor(), (y * scale).floor());

  /// Straightens the sheet that [pageToImage] locates in [gray].
  static FlatPage build(cv.Mat gray, Homography pageToImage) {
    const toMm = Homography([
      1 / scale, 0, 0.5 / scale, //
      0, 1 / scale, 0.5 / scale, //
      0, 0, 1,
    ]);
    final h = pageToImage.after(toMm);
    final flat = cv.warpPerspective(
      gray,
      cv.Mat.fromList(3, 3, cv.MatType.CV_64FC1, h.m),
      (width, height),
      flags: cv.INTER_LINEAR | cv.WARP_INVERSE_MAP,
      borderMode: cv.BORDER_REPLICATE,
    );
    final even = _removeShadows(flat);
    final pixels = Uint8List.fromList(even.data);
    return FlatPage._(even, pixels, _blackLevel(pixels));
  }

  /// Divides the page by its own illumination.
  ///
  /// Closing with a window wider than any mark removes the ink but keeps the
  /// edges of shadows where they are, unlike a plain blur.
  static cv.Mat _removeShadows(cv.Mat flat) {
    const perMm = 2;
    const window = 23; // 11.5 mm
    final small = cv.resize(flat, (
      (SheetMetrics.pageWidth * perMm).round(),
      (SheetMetrics.pageHeight * perMm).round(),
    ), interpolation: cv.INTER_AREA);
    final paper = cv.medianBlur(
      cv.morphologyEx(
        small,
        cv.MORPH_CLOSE,
        cv.getStructuringElement(cv.MORPH_RECT, (window, window)),
        borderType: cv.BORDER_REPLICATE,
      ),
      5,
    );
    final light = cv.resize(paper, (
      width,
      height,
    ), interpolation: cv.INTER_LINEAR);
    return cv.divide(flat, light, scale: 255);
  }

  static double _blackLevel(Uint8List pixels) {
    // Middle of the black frame that all four markers have.
    const ring = (SheetMetrics.markerSize + SheetMetrics.markerHole) / 4;
    final levels = <double>[];
    for (final (cx, cy) in SheetMetrics.markers) {
      var sum = 0;
      var count = 0;
      for (var t = -ring; t <= ring; t += 0.25) {
        for (final (dx, dy) in [(t, -ring), (t, ring), (-ring, t), (ring, t)]) {
          final x = ((cx + dx) * scale).floor();
          final y = ((cy + dy) * scale).floor();
          sum += pixels[y * width + x];
          count++;
        }
      }
      levels.add(sum / count);
    }
    levels.sort();
    // Print is never brighter than this; the cap avoids dividing by zero.
    return math.min((levels[1] + levels[2]) / 2, 200);
  }

  /// Blur of the photo as a standard deviation in millimetres, measured where
  /// the sheet has perfectly sharp print: the outer edges of the markers.
  ///
  /// Motion blurs one direction only, so the worse direction counts.
  double measureBlur() {
    final across = <double>[];
    final down = <double>[];
    const half = SheetMetrics.markerSize / 2;
    for (final (cx, cy) in SheetMetrics.markers) {
      for (final along in const [-2.4, -1.2, 0.0, 1.2, 2.4]) {
        for (final side in const [-1, 1]) {
          across.add(
            _edgeWidth((d) => atMm(cx + side * (half + d), cy + along)),
          );
          down.add(_edgeWidth((d) => atMm(cx + along, cy + side * (half + d))));
        }
      }
    }
    // Distance between 20% and 80% of a blurred step, in standard deviations.
    return math.max(median(across), median(down)) / 1.683;
  }

  static double _edgeWidth(double Function(double mm) darknessAt) {
    const reach = 2.0;
    const step = 1 / scale;
    const count = 2 * reach ~/ step;
    final profile = [
      for (var i = 0; i <= count; i++) darknessAt(-reach + i * step),
    ];
    final high = profile.reduce(math.max);
    final low = profile.reduce(math.min);
    if (high - low < 0.2) return 2 * reach;
    double crossing(double level) {
      final limit = low + (high - low) * level;
      for (var i = profile.indexOf(high) + 1; i < profile.length; i++) {
        if (profile[i] <= limit) {
          final before = profile[i - 1];
          return (i - (limit - profile[i]) / (before - profile[i])) * step;
        }
      }
      return 2 * reach;
    }

    return crossing(0.2) - crossing(0.8);
  }
}

double median(List<double> values) => quantile(values, 0.5);

double quantile(List<double> values, double q) {
  final sorted = [...values]..sort();
  final at = (sorted.length - 1) * q;
  final low = at.floor();
  final high = math.min(low + 1, sorted.length - 1);
  return sorted[low] + (sorted[high] - sorted[low]) * (at - low);
}
