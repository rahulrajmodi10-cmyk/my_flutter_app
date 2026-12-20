import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/time_format_provider.dart';
import '../utils/time_format.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// Read-only audit trail (admin only — the `audit_log` RLS policy restricts
/// reads to admins).
///
/// Every insert/update on `guest`, `booking` and `payment` is recorded by a
/// Postgres trigger, so this shows who changed what.
class AuditLogScreen extends ConsumerWidget {
  const AuditLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(dbProvider);
    final isAdmin = ref.watch(staffProvider).asData?.value?.isAdmin ?? false;

    if (!isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Audit log')),
        body: const AppEmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Admin only',
          message: 'Admin rights are needed to view the audit log.',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Audit log')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: db.auditLog(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const AppLoading(label: 'Loading audit trail…');
          }
          if (snap.hasError) {
            return AppErrorState(message: 'Could not load the audit log:\n${snap.error}');
          }
          final rows = snap.data ?? [];
          if (rows.isEmpty) {
            return const AppEmptyState(
              icon: Icons.history_rounded,
              title: 'No audit entries yet',
              message: 'Changes to guests, bookings and payments will appear here.',
            );
          }
          final use24 = ref.watch(timeFormatProvider).asData?.value ?? false;
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final r = rows[i];
              final details = r['details'];
              final action = (r['action'] as String? ?? '?').toUpperCase();
              final who = r['staff_id'] == null
                  ? 'system'
                  : '${String.fromCharCodes(r['staff_id'].toString().codeUnits.take(8))}…';
              final summary = details is Map && details['name'] != null
                  ? '${details['name']}'
                  : (details is Map && details['folio_id'] != null
                      ? 'folio ${String.fromCharCodes(details['folio_id'].toString().codeUnits.take(8))}…'
                      : (details is Map && details['number'] != null
                          ? '${details['number']}'
                          : ''));
              final color = _colorFor(action);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(_iconFor(action), color: color, size: 19),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                StatusPill(label: action, color: color),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${r['entity']}${summary.isEmpty ? '' : ' — $summary'}',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.navy,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(Icons.person_outline_rounded,
                                    size: 13, color: AppColors.textMuted),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    '$who  •  ${TimeFormat.format(DateTime.parse(r['at'] as String), use24: use24)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  IconData _iconFor(String? action) {
    switch (action) {
      case 'INSERT':
        return Icons.add_circle_outline_rounded;
      case 'UPDATE':
        return Icons.edit_outlined;
      case 'DELETE':
        return Icons.delete_outline_rounded;
      default:
        return Icons.history_rounded;
    }
  }

  Color _colorFor(String? action) {
    switch (action) {
      case 'INSERT':
        return AppColors.success;
      case 'UPDATE':
        return AppColors.info;
      case 'DELETE':
        return AppColors.danger;
      default:
        return AppColors.textMuted;
    }
  }
}
