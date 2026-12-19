import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../models/staff.dart';
import '../services/db_service.dart';

/// The database service.
///
/// [Supabase.instance] throws when the client has not been initialized yet —
/// i.e. when the app was built without `--dart-define=SUPABASE_URL/…` and
/// nothing has been saved on the device yet. Reading this provider must not
/// crash the app: the login screen shows the "Connection settings" form in
/// that case, and the provider is invalidated once credentials are saved.
final dbProvider = Provider<DbService>((ref) {
  try {
    return DbService(Supabase.instance.client);
  } catch (_) {
    // Placeholder client so the UI still renders. Any actual request fails
    // with a network error until the user saves connection settings.
    return DbService(SupabaseClient(
      SupabaseConfig.url.isEmpty
          ? 'https://not-configured.invalid'
          : SupabaseConfig.url,
      SupabaseConfig.anonKey.isEmpty ? 'not-configured' : SupabaseConfig.anonKey,
    ));
  }
});

final authStateProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(dbProvider).onAuthStateChange;
});

final staffProvider = FutureProvider<Staff?>((ref) async {
  // Await the first auth emission so "loading" is never mistaken for
  // "signed out" (which flickered admin UI / bounced routes on startup).
  final auth = await ref.watch(authStateProvider.future);
  if (auth.session == null) return null;
  final db = ref.read(dbProvider);
  final staff = await db.currentStaff();
  if (staff == null) {
    // Authenticated but no staff profile (revoked/non-staff account):
    // sign out instead of admitting them to permanently empty screens.
    await db.signOut();
  }
  return staff;
});

final authControllerProvider = Provider<AuthController>(
  (ref) => AuthController(ref.watch(dbProvider)),
);

class AuthController {
  final DbService _db;
  AuthController(this._db);

  Future<Staff> signIn(String email, String pin) => _db.signInWithPin(email, pin);
  Future<void> signOut() => _db.signOut();
}
