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
              ListTile(title: const Text('Property'), subtitle: Text(p.name)),
              ListTile(title: const Text('Legal name'), subtitle: Text(p.legalName)),
              ListTile(title: const Text('GSTIN'), subtitle: Text(p.gstin)),
              ListTile(
                  title: const Text('State'),
                  subtitle: Text('${p.stateName} (${p.stateCode})')),
              ListTile(
                  title: const Text('Invoice prefix'),
                  subtitle: Text(p.invoicePrefix),
                  trailing: isAdmin ? const Icon(Icons.edit) : null),
              ListTile(
                  title: const Text('Check-in / check-out'),
                  subtitle: Text('${p.checkInTime} / ${p.checkOutTime}')),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.meeting_room),
                title: const Text('Rooms & categories'),
                subtitle: const Text('Manage the 32 rooms'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/rooms-admin'),
              ),
              ListTile(
                leading: const Icon(Icons.restaurant),
                title: const Text('Extras (food, laundry, …)'),
                trailing: isAdmin ? const Icon(Icons.chevron_right) : null,
              ),
              ListTile(
                leading: const Icon(Icons.people),
                title: const Text('Staff accounts'),
                trailing: isAdmin ? const Icon(Icons.chevron_right) : null,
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
}
