/// Current app version.
///
/// Keep [version] in sync with `version:` in pubspec.yaml (without the
/// `+build` suffix). It is compared against the latest GitHub Release tag to
/// decide whether an in-app update is available.
class AppInfo {
  static const String version = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.0.8',
  );
}
