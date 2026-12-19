import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/property.dart';
import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';

final _propertyProvider = FutureProvider<Property>((ref) {
  return ref.watch(dbProvider).property();
});

/// Admin settings: property + GST details, room setup. Read-only for
/// receptionists (RLS enforces admin-only writes too).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final propertyAsync = ref.watch(_propertyProvider);
    final staff = ref.watch(staffProvider);
    final board = ref.watch(roomBoardProvider);
    final isAdmin = staff.asData?.value?.isAdmin ?? false;
    final roomCount = board.asData?.value.length;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: propertyAsync.when(
        data: (p) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(title: const Text('Property'), subtitle: Text(p.name)),
            ListTile(title: const Text('Legal name'), subtitle: Text(p.legalName)),
            ListTile(title: const Text('GSTIN'), subtitle: Text(p.gstin)),
            ListTile(
                title: const Text('State'),
                subtitle: Text('${p.stateName} (${p.stateCode})')),
            ListTile(
              title: const Text('Invoice prefix'),
              subtitle: Text(p.invoicePrefix),
              trailing: isAdmin ? const Icon(Icons.edit) : null,
              onTap: isAdmin ? () => _editInvoicePrefix(context, ref, p) : null,
            ),
            ListTile(
                title: const Text('Check-in / check-out'),
                subtitle: Text('${p.checkInTime} / ${p.checkOutTime}')),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.meeting_room),
              title: const Text('Rooms & categories'),
              subtitle: Text(roomCount != null
                  ? 'Manage the $roomCount rooms'
                  : 'Manage rooms'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/rooms-admin'),
            ),
            if (!isAdmin)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('You are signed in as receptionist — admin rights needed to change settings.'),
              ),
          ],
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading settings: $e')),
      ),
    );
  }

  Future<void> _editInvoicePrefix(
      BuildContext context, WidgetRef ref, Property current) async {
    final db = ref.read(dbProvider);
    final controller = TextEditingController(text: current.invoicePrefix);
    String? error;
    final prefix = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialogState) => AlertDialog(
          title: const Text('Invoice prefix'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                  labelText: 'Prefix (e.g. INV, GP-INV)',
                  border: OutlineInputBorder()),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!,
                    style: const TextStyle(color: Colors.red)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final t = controller.text.trim().toUpperCase();
                if (t.isEmpty || t.length > 10 || RegExp(r'[^A-Z0-9-]').hasMatch(t)) {
                  setDialogState(() =>
                      error = 'Use 1–10 chars: letters, digits, hyphen');
                } else {
                  Navigator.pop(c, t);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (prefix == null || prefix == current.invoicePrefix || !context.mounted) return;
    try {
      await db.updateInvoicePrefix(prefix);
      ref.invalidate(_propertyProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Invoice prefix updated to $prefix')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update prefix: $e')),
        );
      }
    }
  }
}
