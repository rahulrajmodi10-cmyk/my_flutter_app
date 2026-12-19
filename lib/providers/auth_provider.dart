import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/staff.dart';
import '../services/db_service.dart';

final dbProvider = Provider<DbService>(
  (ref) => DbService(Supabase.instance.client),
);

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
