import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/app_version.dart';

/// A newer GitHub release found by [UpdateService].
class AppUpdate {
  final String version;
  final String tag;
  final String title;
  final String notes;
  final String releaseUrl;
  final String? downloadUrl;
  final String? assetName;
  /// Lowercase hex SHA-256 from the GitHub release asset's `digest` field.
  final String? sha256Digest;

  const AppUpdate({
    required this.version,
    required this.tag,
    required this.title,
    required this.notes,
    required this.releaseUrl,
    this.downloadUrl,
    this.assetName,
    this.sha256Digest,
  });
}

final updateServiceProvider = Provider<UpdateService>((ref) {
  final service = UpdateService();
  ref.onDispose(service.close);
  return service;
});

/// Checks the repository's latest GitHub Release for a newer app version.
class UpdateService {
  static const String repo = 'rahulrajmodi10-cmyk/my_flutter_app';
  static const String latestReleaseUrl =
      'https://api.github.com/repos/$repo/releases/latest';

  final http.Client _client;

  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  void close() => _client.close();

  /// Returns the newer release, or `null` when this build is up to date.
  /// Throws on network/API errors (callers decide whether to surface them).
  Future<AppUpdate?> checkForUpdate({
    String currentVersion = AppInfo.version,
  }) async {
    final response = await _client
        .get(
          Uri.parse(latestReleaseUrl),
          headers: const {
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'gphms-app',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw Exception('GitHub returned HTTP ${response.statusCode}');
    }
    final json = jsonDecode(response.body);
    if (json is! Map<String, dynamic>) return null;
    return parseRelease(json, currentVersion: currentVersion);
  }

  /// Parse a GitHub release payload and select this platform's asset.
  /// Visible for tests.
  AppUpdate? parseRelease(
    Map<String, dynamic> json, {
    required String currentVersion,
  }) {
    if (json['draft'] == true) return null;
    final tag = (json['tag_name'] ?? '').toString();
    final name = (json['name'] ?? '').toString();
    final version = normalizeVersion(tag.isNotEmpty ? tag : name);
    if (version.isEmpty || !isNewerVersion(version, currentVersion)) {
      return null;
    }
    final rawAssets = json['assets'];
    final assets = rawAssets is List
        ? rawAssets
              .whereType<Map>()
              .map((a) => Map<String, dynamic>.from(a))
              .toList()
        : <Map<String, dynamic>>[];
    final asset = _pickAsset(assets);
    return AppUpdate(
      version: version,
      tag: tag.isNotEmpty ? tag : 'v$version',
      title: name.isNotEmpty ? name : 'v$version',
      notes: (json['body'] ?? '').toString(),
      releaseUrl: (json['html_url'] ?? '').toString().isNotEmpty
          ? json['html_url'].toString()
          : 'https://github.com/$repo/releases',
      downloadUrl: asset?['browser_download_url'] as String?,
      assetName: asset?['name'] as String?,
      sha256Digest: sha256FromDigest(asset?['digest']),
    );
  }

  /// GitHub returns release asset digests as `sha256:<hex>`.
  /// Returns `null` when the field is missing or malformed.
  static String? sha256FromDigest(Object? raw) {
    if (raw is! String) return null;
    final match = RegExp(r'^sha256:([0-9a-fA-F]{64})$').firstMatch(raw.trim());
    return match?.group(1)?.toLowerCase();
  }

  static Map<String, dynamic>? _pickAsset(List<Map<String, dynamic>> assets) {
    if (assets.isEmpty) return null;
    String? preferredEnding;
    if (!kIsWeb) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        preferredEnding = '.apk';
      } else if (defaultTargetPlatform == TargetPlatform.windows) {
        preferredEnding = 'windows.zip';
      }
    }
    if (preferredEnding == null) return null;
    for (final asset in assets) {
      final name = (asset['name'] ?? '').toString().toLowerCase();
      final url = (asset['browser_download_url'] ?? '').toString();
      if (name.endsWith(preferredEnding) && url.isNotEmpty) return asset;
    }
    return null;
  }

  /// Extract `1.2.3` from tags/names like `v1.2.3`, `release-v1.2.3+4`.
  static String normalizeVersion(String raw) {
    final match = RegExp(r'(\d+(?:\.\d+)*)').firstMatch(raw.trim());
    return match?.group(1) ?? '';
  }

  /// True when [latest] is a strictly higher dotted version than [current].
  static bool isNewerVersion(String latest, String current) {
    final a = latest.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final b = current.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final length = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av > bv;
    }
    return false;
  }
}
