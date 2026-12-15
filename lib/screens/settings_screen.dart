import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/property.dart';
import '../providers/auth_provider.dart';

/// Admin settings: property + GST details, room setup. Read-only for
/// receptionists (RLS enforces admin-only writes too).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);
    final staff = ref.watch(staffProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: FutureBuilder<Property>(
        future: db.property(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final p = snap.data!;
          final isAdmin = staff.asData?.value?.isAdmin ?? false;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ListTile(
                title: const Text('Property'),
                subtitle: Text('${p.name}\n${p.address}'),
                isThreeLine: true,
                trailing: isAdmin ? const Icon(Icons.edit) : null,
                onTap: isAdmin ? () => _editProperty(context, ref, p) : null,
              ),
              ListTile(title: const Text('Legal name'), subtitle: Text(p.legalName)),
              ListTile(title: const Text('GSTIN'), subtitle: Text(p.gstin)),
              ListTile(title: const Text('Phone'), subtitle: Text(p.phone)),
              ListTile(
                  title: const Text('State'),
                  subtitle: Text('${p.stateName} (${p.stateCode})')),
              ListTile(
                  title: const Text('Invoice prefix'),
                  subtitle: Text(p.invoicePrefix)),
              ListTile(
                  title: const Text('Check-in / check-out'),
                  subtitle: Text('${p.checkInTime} / ${p.checkOutTime}')),
              if (isAdmin)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _editProperty(context, ref, p),
                    icon: const Icon(Icons.edit),
                    label: const Text('Edit property & GSTIN'),
                  ),
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.meeting_room),
                title: const Text('Rooms & categories'),
                subtitle: const Text('Add/delete rooms per floor'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/rooms-admin'),
              ),
              ListTile(
                leading: const Icon(Icons.restaurant),
                title: const Text('Extras (food, laundry, …)'),
                subtitle: const Text('Billable add-ons & their GST rates'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/extras-admin'),
              ),
              ListTile(
                leading: const Icon(Icons.people),
                title: const Text('Staff accounts'),
                subtitle: const Text('Who can sign in'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _showStaff(context, ref),
              ),
              if (!isAdmin)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('You are signed in as receptionist — admin rights needed to change settings.'),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editProperty(BuildContext context, WidgetRef ref, Property p) async {
    final name = TextEditingController(text: p.name);
    final legal = TextEditingController(text: p.legalName);
    final address = TextEditingController(text: p.address);
    final phone = TextEditingController(text: p.phone);
    final gstin = TextEditingController(text: p.gstin);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Edit property'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Hotel name')),
            TextField(controller: legal, decoration: const InputDecoration(labelText: 'Legal name (on invoices)')),
            TextField(controller: address, decoration: const InputDecoration(labelText: 'Address'), maxLines: 2),
            TextField(controller: phone, decoration: const InputDecoration(labelText: 'Phone'), keyboardType: TextInputType.phone),
            TextField(controller: gstin, decoration: const InputDecoration(labelText: 'GSTIN (15 chars)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final db = ref.read(dbProvider);
    try {
      await db.updateProperty({
        'name': name.text.trim(),
        'legal_name': legal.text.trim(),
        'address': address.text.trim(),
        'phone': phone.text.trim(),
        'gstin': gstin.text.trim(),
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved — reopen Settings to see changes')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save failed: $e')));
      }
    }
  }

  Future<void> _showStaff(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final rows = await db.listStaff();
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Staff accounts'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: rows
              .map((s) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.person),
                    title: Text(s['name'] as String),
                    subtitle: Text('${s['email']} — ${s['role']}'),
                  ))
              .toList(),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))],
      ),
    );
  }
}
