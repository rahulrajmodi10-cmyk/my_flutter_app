import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Native share sheet: write the file to a temporary file and hand it to
/// the OS share sheet (WhatsApp, email, Drive, printer, …).
Future<void> shareFile(Uint8List bytes, String filename, {String? text}) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$filename');
  await file.writeAsBytes(bytes);
  await SharePlus.instance.share(ShareParams(
    files: [XFile(file.path)],
    subject: filename,
    text: text,
  ));
}
