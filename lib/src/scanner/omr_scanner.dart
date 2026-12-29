import 'dart:isolate';
import 'dart:typed_data';

import '../models/omr_exception.dart';
import '../models/omr_result.dart';
import '../models/omr_template.dart';
import 'omr_scan_config.dart';
import 'scan_pipeline.dart';

/// Reads filled answer sheets from photos or scans, entirely on the device.
///
/// The work runs in a background isolate, so the UI stays responsive.
///
/// ```dart
/// final result = await OmrScanner().scan(imageBytes, template: template);
/// ```
class OmrScanner {
  /// Creates a scanner. Throws an [ArgumentError] when [config] is not valid.
  OmrScanner({this.config = const OmrScanConfig()}) {
    config.validate();
  }

  /// The tuning values of this scanner.
  final OmrScanConfig config;

  /// Reads one page from the bytes of a JPEG, PNG or WebP image.
  ///
  /// The page number of a sheet with several pages comes from the QR code. If
  /// that is damaged, pass [page] to say which page it is.
  ///
  /// Bubbles that are neither clearly filled nor clearly empty are reported
  /// as unclear and never guessed.
  ///
  /// Throws an [OmrException] when the image cannot be read.
  Future<OmrResult> scan(
    Uint8List imageBytes, {
    required OmrTemplate template,
    int? page,
  }) {
    if (page != null) {
      RangeError.checkValueInInterval(page, 1, template.pageCount, 'page');
    }
    final config = this.config;
    return Isolate.run(
      () => scanPhoto(imageBytes, template, config, page: page),
      debugName: 'omr_kit scan',
    );
  }

  /// Reads all pages of one student's sheet and combines them.
  ///
  /// The images may be in any order. Throws an [OmrException] when an image
  /// cannot be read, and an [ArgumentError] when the pages do not belong
  /// together, see [OmrResult.merge].
  Future<OmrResult> scanPages(
    List<Uint8List> images, {
    required OmrTemplate template,
  }) async {
    final results = <OmrResult>[];
    // One at a time: each photo needs tens of megabytes while it is read.
    for (final image in images) {
      results.add(await scan(image, template: template));
    }
    return OmrResult.merge(results);
  }
}
