import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';

/// Live property name shown on the dashboard and login screens.
final propertyNameProvider = FutureProvider.autoDispose<String>((ref) async {
  final p = await ref.watch(dbProvider).property();
  return p.name;
});
