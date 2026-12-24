import 'update_installer_stub.dart'
    if (dart.library.io) 'update_installer_io.dart'
    as impl;

/// Downloads an Android update APK and hands it to the system installer.
///
/// Only used on Android; other platforms open the release download in the
/// browser. The conditional import keeps `dart:io` out of the web build.
Future<bool> canInstallPackages() => impl.canInstallPackages();

Future<void> openInstallPermissionSettings() =>
    impl.openInstallPermissionSettings();

Future<String> installApk(String path) => impl.installApk(path);

Future<String> downloadApk({
  required String url,
  required String fileName,
  required String expectedSha256,
  required void Function(int received, int total) onProgress,
}) => impl.downloadApk(
  url: url,
  fileName: fileName,
  expectedSha256: expectedSha256,
  onProgress: onProgress,
);
