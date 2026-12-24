import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const MethodChannel _channel = MethodChannel('gphms/updater');

bool get _isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Whether Android allows this app to launch the package installer.
Future<bool> canInstallPackages() async {
  if (!_isAndroid) return true;
  final allowed = await _channel.invokeMethod<bool>('canInstallPackages');
  return allowed ?? false;
}

/// Open Android's "Install unknown apps" settings for gphms.
Future<void> openInstallPermissionSettings() async {
  if (!_isAndroid) return;
  await _channel.invokeMethod<void>('openInstallPermissionSettings');
}

/// Launch the system package installer for a downloaded APK.
///
/// Returns `started`, `permission_required`, or an error description.
Future<String> installApk(String path) async {
  if (!_isAndroid) return 'unsupported';
  try {
    final status = await _channel.invokeMethod<String>('installApk', {
      'path': path,
    });
    return status ?? 'failed';
  } on PlatformException catch (e) {
    return e.message ?? e.code;
  }
}

/// Stream the APK to the app cache directory and verify its SHA-256 against
/// the GitHub release asset digest before handing it to the system installer.
Future<String> downloadApk({
  required String url,
  required String fileName,
  required String expectedSha256,
  required void Function(int received, int total) onProgress,
}) async {
  final expected = expectedSha256.trim().toLowerCase();
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expected)) {
    throw Exception('Release APK has no valid SHA-256 digest');
  }

  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  if (await file.exists() &&
      await _looksLikeApk(file) &&
      await _sha256Hex(file) == expected) {
    final length = await file.length();
    onProgress(length, length);
    return file.path;
  }
  // Stale or tampered cached file: never install it.
  if (await file.exists()) await file.delete();

  final client = http.Client();
  IOSink? sink;
  File? part;
  try {
    final request = http.Request('GET', Uri.parse(url));
    request.headers['User-Agent'] = 'gphms-app';
    final response = await client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Download failed (HTTP ${response.statusCode})');
    }
    final total = response.contentLength ?? -1;
    part = File('${file.path}.part');
    sink = part.openWrite();
    final hash = _Sha256Sink();
    var received = 0;
    await for (final chunk in response.stream) {
      sink.add(chunk);
      hash.add(chunk);
      received += chunk.length;
      onProgress(received, total);
    }
    await sink.flush();
    await sink.close();
    sink = null;
    final actual = hash.close();
    if (actual != expected) {
      throw Exception('Update checksum mismatch — download refused');
    }
    if (await file.exists()) await file.delete();
    await part.rename(file.path);
    if (!await _looksLikeApk(file)) {
      await file.delete();
      throw Exception('Downloaded file is not a valid APK');
    }
    onProgress(received, total > 0 ? total : received);
    return file.path;
  } finally {
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (part != null && await part.exists()) await part.delete();
    } catch (_) {}
    client.close();
  }
}

Future<String> _sha256Hex(File file) async {
  final hash = _Sha256Sink();
  await for (final chunk in file.openRead()) {
    hash.add(chunk);
  }
  return hash.close();
}

/// Streaming SHA-256 using only the public `crypto` Converter API.
class _Sha256Sink {
  final _DigestSink _result = _DigestSink();
  late final _sink = sha256.startChunkedConversion(_result);

  void add(List<int> chunk) => _sink.add(chunk);

  String close() {
    _sink.close();
    return _result.value.toString();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// APK files are ZIP archives, so they start with the bytes `PK`.
Future<bool> _looksLikeApk(File file) async {
  try {
    if (await file.length() < 4) return false;
    final raf = await file.open();
    try {
      final header = await raf.read(2);
      return header.length == 2 && header[0] == 0x50 && header[1] == 0x4B;
    } finally {
      await raf.close();
    }
  } catch (_) {
    return false;
  }
}
