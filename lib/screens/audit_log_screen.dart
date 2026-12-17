import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/auth_provider.dart';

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
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Admin rights are needed to view the audit log.'),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Audit log')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: db.auditLog(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load the audit log:\n${snap.error}'),
              ),
            );
          }
          final rows = snap.data ?? [];
          if (rows.isEmpty) {
            return const Center(child: Text('No audit entries yet.'));
          }
          final fmt = DateFormat('dd-MM-yyyy HH:mm');
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final r = rows[i];
              final details = r['details'];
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
              return ListTile(
                dense: true,
                leading: Icon(_iconFor(r['action'] as String?)),                title: Text(
                  '${(r['action'] as String? ?? '?').toUpperCase()} ${r['entity']}'
                  '${summary.isEmpty ? '' : ' — $summary'}',
                ),
                subtitle: Text(
                  '$who  •  ${fmt.format(DateTime.parse(r['at'] as String).toLocal())}',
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
        return Icons.add_circle_outline;
      case 'UPDATE':
        return Icons.edit_outlined;
      case 'DELETE':
        return Icons.delete_outline;
      default:
        return Icons.history;
    }
  }
}
