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
  final auth = ref.watch(authStateProvider).valueOrNull;
  if (auth?.session == null) return null;
  return ref.watch(dbProvider).currentStaff();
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
