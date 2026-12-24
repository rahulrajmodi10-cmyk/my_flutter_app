/// Web / non-IO fallback. The update dialog never calls these on web;
/// non-Android platforms open the download in the browser instead.
Future<bool> canInstallPackages() async => false;

Future<void> openInstallPermissionSettings() async {}

Future<String> installApk(String path) async => 'unsupported';

Future<String> downloadApk({
  required String url,
  required String fileName,
  required String expectedSha256,
  required void Function(int received, int total) onProgress,
}) async => throw UnsupportedError('APK download is only supported on Android');
