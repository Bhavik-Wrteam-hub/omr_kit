import 'package:flutter/foundation.dart';

/// Tuning values for the scanner. The defaults suit phone photos and flatbed
/// scans of sheets filled with a dark pen or pencil.
///
/// Fill values are relative to the sheet: 0 is a typical empty bubble and 1 a
/// typical filled one. Everything between [blankBelow] and [filledAbove] is
/// reported as unclear, so widening that range makes the scanner more careful
/// and sends more answers to a person.
@immutable
class OmrScanConfig {
  /// Creates a configuration.
  const OmrScanConfig({
    this.filledAbove = 0.7,
    this.blankBelow = 0.2,
    this.minMarkContrast = 0.3,
    this.maxBlur = 0.45,
    this.includePageImage = true,
    this.pageImageQuality = 80,
  });

  /// Fill value from which a bubble counts as filled. A half-filled bubble
  /// reaches up to about 0.67, so the default leaves it to a person.
  final double filledAbove;

  /// Fill value up to which a bubble counts as empty.
  final double blankBelow;

  /// How much darker than an empty bubble a mark must be to count as fully
  /// filled, where 1 is the difference between white paper and black print.
  ///
  /// Keeps faint smudges on an otherwise blank sheet from being treated as the
  /// typical mark of that sheet. Lower it for very light pencils.
  final double minMarkContrast;

  /// Largest accepted blur, as the standard deviation in millimetres on the
  /// sheet. Blurrier photos fail with `OmrErrorCode.imageBlurred`.
  final double maxBlur;

  /// Whether to return the straightened, shadow-free page as a JPEG. The
  /// overlay widget uses it. Turn it off to save memory in bulk scans.
  final bool includePageImage;

  /// JPEG quality of the page image, from 1 to 100.
  final int pageImageQuality;

  /// Throws an [ArgumentError] when a value makes no sense.
  void validate() {
    void check(bool ok, Object value, String name, String rule) {
      if (!ok) throw ArgumentError.value(value, name, rule);
    }

    check(
      blankBelow > 0 && blankBelow < 1,
      blankBelow,
      'blankBelow',
      'must be between 0 and 1',
    );
    check(
      filledAbove > blankBelow && filledAbove < 1,
      filledAbove,
      'filledAbove',
      'must be between blankBelow and 1',
    );
    check(
      minMarkContrast > 0 && minMarkContrast < 1,
      minMarkContrast,
      'minMarkContrast',
      'must be between 0 and 1',
    );
    check(maxBlur > 0, maxBlur, 'maxBlur', 'must be positive');
    check(
      pageImageQuality >= 1 && pageImageQuality <= 100,
      pageImageQuality,
      'pageImageQuality',
      'must be between 1 and 100',
    );
  }
}
