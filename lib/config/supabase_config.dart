import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase credentials.
///
/// Sources, in priority order:
///  1. Values saved at runtime on the login screen (SharedPreferences) —
///     this is how the prebuilt APK gets configured.
///  2. Build-time `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`
class SupabaseConfig {
  static const _urlEnv = String.fromEnvironment('SUPABASE_URL');
  static const _keyEnv = String.fromEnvironment('SUPABASE_ANON_KEY');

  static String url = _urlEnv;
  static String anonKey = _keyEnv;
  static bool _initialized = false;

  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;

  /// Load any runtime-saved credentials (called once from main()).
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final u = prefs.getString('supabase_url');
    final k = prefs.getString('supabase_anon_key');
    if (u != null && u.isNotEmpty) url = u;
    if (k != null && k.isNotEmpty) anonKey = k;
  }

  /// Persist credentials and (re)initialize if possible.
  ///
  /// The Supabase client is a process-wide singleton, so switching projects
  /// requires re-initializing it. [ensureInitialized] tracks the URL/key it
  /// was initialized with and re-initializes when they change.
  static Future<void> save(String newUrl, String newKey) async {
    url = newUrl;
    anonKey = newKey;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('supabase_url', newUrl);
    await prefs.setString('supabase_anon_key', newKey);
    await ensureInitialized();
  }

  /// The URL/key the current client was initialized with (null = not yet).
  static String? _initializedUrl;
  static String? _initializedKey;

  static bool get isInitialized => _initializedUrl != null;

  static Future<void> ensureInitialized() async {
    if (!isConfigured) return;
    // Already initialized with these exact credentials — nothing to do.
    if (_initialized && _initializedUrl == url && _initializedKey == anonKey) {
      return;
    }
    if (_initialized) {
      // The credentials changed. `Supabase.initialize` silently skips when
      // the singleton already exists, so the old client has to be disposed
      // first — otherwise the app would keep talking to the old project.
      await Supabase.instance.dispose();
      _initialized = false;
    }
    await Supabase.initialize(url: url, publishableKey: anonKey);
    _initialized = true;
    _initializedUrl = url;
    _initializedKey = anonKey;
  }
}
