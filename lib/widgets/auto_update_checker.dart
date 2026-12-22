import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/update_service.dart';
import 'update_dialog.dart';

/// Checks for a newer GitHub Release once when the dashboard opens and offers
/// an in-app update. Never blocks or breaks the app (offline/API errors are
/// ignored) and does not prompt again for a version the user skipped.
class AutoUpdateChecker extends ConsumerStatefulWidget {
  final Widget child;

  const AutoUpdateChecker({super.key, required this.child});

  @override
  ConsumerState<AutoUpdateChecker> createState() => _AutoUpdateCheckerState();
}

class _AutoUpdateCheckerState extends ConsumerState<AutoUpdateChecker> {
  static const _lastCheckKey = 'update_last_auto_check_ms';
  static const _skippedVersionKey = 'update_skipped_version';
  static const _checkInterval = Duration(hours: 6);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final last = prefs.getInt(_lastCheckKey) ?? 0;
      if (last > 0 && now - last < _checkInterval.inMilliseconds) return;
      if (!mounted) return;

      final update = await ref.read(updateServiceProvider).checkForUpdate();
      await prefs.setInt(_lastCheckKey, now);
      if (update == null || !mounted) return;
      if (prefs.getString(_skippedVersionKey) == update.version) return;

      final skipped = await showUpdateDialog(context, update);
      if (skipped) {
        await prefs.setString(_skippedVersionKey, update.version);
      }
    } catch (_) {
      // Auto update check must never interrupt or break the app.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
