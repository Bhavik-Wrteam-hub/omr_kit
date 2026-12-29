/// Why a scan could not produce a result.
enum OmrErrorCode {
  /// The four corner markers were not found. Usually part of the sheet is
  /// outside the photo, a corner is covered, or the photo is not of a sheet.
  markersNotFound,

  /// The photo is too blurred to read the bubbles reliably.
  imageBlurred,

  /// The sheet was printed from a different template, or the printed bubbles
  /// are not where the template expects them.
  wrongTemplate,

  /// The bytes are not a readable image, or the image is too small.
  invalidImage,
}

/// Thrown by the scanner when an image cannot be read.
///
/// Switch on [code] to show your own message:
///
/// ```dart
/// try {
///   final result = await OmrScanner().scan(bytes, template: template);
/// } on OmrException catch (e) {
///   if (e.code == OmrErrorCode.imageBlurred) askForSharperPhoto();
/// }
/// ```
class OmrException implements Exception {
  /// Creates an exception with a [code] and a developer-readable [message].
  const OmrException(this.code, this.message);

  /// What went wrong.
  final OmrErrorCode code;

  /// English description for logs and debugging.
  final String message;

  @override
  String toString() => 'OmrException(${code.name}): $message';
}
