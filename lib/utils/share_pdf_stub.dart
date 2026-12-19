import 'dart:typed_data';

/// Web (and any platform without `dart:io`) fallback: there is no native
/// share sheet, so the caller is expected to offer the PDF through the
/// `printing` package (browser print preview / download).
Future<void> sharePdf(Uint8List bytes, String filename, {String? text}) async {
  // Intentionally empty.
}
