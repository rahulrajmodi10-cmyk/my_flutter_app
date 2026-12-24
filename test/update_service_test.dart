import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/config/app_version.dart';
import 'package:gphms/services/update_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _releaseJson({
  required String tag,
  String body = 'Bug fixes',
  List<Map<String, dynamic>> assets = const [],
}) => jsonEncode({
  'tag_name': tag,
  'name': 'Golden Palace HMS $tag',
  'body': body,
  'html_url':
      'https://github.com/rahulrajmodi10-cmyk/my_flutter_app/releases/tag/$tag',
  'draft': false,
  'assets': assets,
});

void main() {
  group('AppInfo.version', () {
    test('matches pubspec.yaml version without the build suffix', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(
        r'^version:\s*(\d+(?:\.\d+)*)\+',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(
        match,
        isNotNull,
        reason: 'pubspec.yaml must have version: x.y.z+n',
      );
      expect(AppInfo.version, match!.group(1));
    });
  });

  group('version comparison', () {
    test('normalizes tags and release titles', () {
      expect(UpdateService.normalizeVersion('v1.2.3'), '1.2.3');
      expect(UpdateService.normalizeVersion('1.2.3+4'), '1.2.3');
      expect(
        UpdateService.normalizeVersion('Golden Palace HMS v1.0.2'),
        '1.0.2',
      );
    });

    test('compares newer dotted versions', () {
      expect(UpdateService.isNewerVersion('1.0.3', '1.0.2'), isTrue);
      expect(UpdateService.isNewerVersion('2.0.0', '1.9.9'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.2', '1.0.2'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.1', '1.0.2'), isFalse);
      expect(UpdateService.isNewerVersion('1.0.10', '1.0.9'), isTrue);
    });
  });

  group('UpdateService.checkForUpdate', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('returns newer release with Android APK asset', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final service = UpdateService(
        client: MockClient((request) async {
          expect(request.url.toString(), UpdateService.latestReleaseUrl);
          expect(request.headers['User-Agent'], 'gphms-app');
          return http.Response(
            _releaseJson(
              tag: 'v1.0.3',
              body: 'Adds auto update',
              assets: [
                {
                  'name': 'gphms-web.zip',
                  'browser_download_url': 'https://example.com/gphms-web.zip',
                },
                {
                  'name': 'gphms-android.apk',
                  'browser_download_url':
                      'https://example.com/gphms-android.apk',
                },
              ],
            ),
            200,
          );
        }),
      );

      final update = await service.checkForUpdate(currentVersion: '1.0.2');
      expect(update, isNotNull);
      expect(update!.version, '1.0.3');
      expect(update.notes, 'Adds auto update');
      expect(update.downloadUrl, 'https://example.com/gphms-android.apk');
      expect(update.assetName, 'gphms-android.apk');
      service.close();
    });

    test('returns null when already on latest version', () async {
      final service = UpdateService(
        client: MockClient(
          (_) async => http.Response(_releaseJson(tag: 'v1.0.2'), 200),
        ),
      );
      final update = await service.checkForUpdate(currentVersion: '1.0.2');
      expect(update, isNull);
      service.close();
    });

    test('exposes the release asset SHA-256 digest for update verification', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final digest = 'a' * 64;
      final service = UpdateService(
        client: MockClient((request) async {
          return http.Response(
            _releaseJson(
              tag: 'v1.0.4',
              assets: [
                {
                  'name': 'gphms-android.apk',
                  'browser_download_url':
                      'https://example.com/gphms-android.apk',
                  'digest': 'sha256:$digest',
                },
              ],
            ),
            200,
          );
        }),
      );

      final update = await service.checkForUpdate(currentVersion: '1.0.3');
      expect(update, isNotNull);
      expect(update!.sha256Digest, digest);
      service.close();
    });

    test('sha256FromDigest rejects missing or malformed digests', () {
      expect(UpdateService.sha256FromDigest('sha256:${'A' * 64}'), 'a' * 64);
      expect(UpdateService.sha256FromDigest('sha256:short'), isNull);
      expect(UpdateService.sha256FromDigest('md5:${'a' * 32}'), isNull);
      expect(UpdateService.sha256FromDigest(null), isNull);
    });

    test('throws on GitHub API failure', () async {
      final service = UpdateService(
        client: MockClient((_) async => http.Response('rate limited', 403)),
      );
      expect(
        () => service.checkForUpdate(currentVersion: '1.0.2'),
        throwsException,
      );
      service.close();
    });
  });
}
