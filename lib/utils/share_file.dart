import 'dart:typed_data';

import 'share_file_stub.dart'
    if (dart.library.io) 'share_file_io.dart' as impl;

/// Share a file (CSV, PDF, ...) via the platform share sheet.
///
/// On web there is no native share sheet, so this is a no-op — the file is
/// offered through the `printing` package instead (browser print preview /
/// download).
Future<void> shareFile(Uint8List bytes, String filename, {String? text}) =>
    impl.shareFile(bytes, filename, text: text);
