import 'dart:typed_data';

import 'share_pdf_stub.dart'
    if (dart.library.io) 'share_pdf_io.dart' as impl;

/// Open the platform share sheet for a PDF.
///
/// On mobile / desktop this opens the native share sheet (WhatsApp, email,
/// Drive, …). On web there is no native share sheet, so this is a no-op —
/// the PDF is offered through the `printing` package instead (browser print
/// preview / download).
Future<void> sharePdf(Uint8List bytes, String filename, {String? text}) =>
    impl.sharePdf(bytes, filename, text: text);
