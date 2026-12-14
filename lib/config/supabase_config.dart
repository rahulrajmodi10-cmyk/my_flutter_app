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
  static Future<void> save(String newUrl, String newKey) async {
    url = newUrl;
    anonKey = newKey;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('supabase_url', newUrl);
    await prefs.setString('supabase_anon_key', newKey);
    await ensureInitialized();
  }

  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    if (!isConfigured) return;
    await Supabase.initialize(url: url, publishableKey: anonKey);
    _initialized = true;
  }
}
