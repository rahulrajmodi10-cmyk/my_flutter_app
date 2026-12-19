import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/property.dart';
import '../providers/auth_provider.dart';
import '../utils/gstin_validator.dart';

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
          if (snap.hasError) {
            return Center(child: Text('Error loading settings: ${snap.error}'));
          }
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
              ListTile(
                title: const Text('GSTIN'),
                subtitle: Text(
                  GstinValidator.isValid(p.gstin)
                      ? '${p.gstin}  ✓ verified'
                      : '${p.gstin}  ⚠ ${GstinValidator.describeProblem(p.gstin) ?? "invalid"}',
                ),
              ),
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
                subtitle: const Text('Add staff, change roles, send PIN resets'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/staff-admin'),
              ),
              ListTile(
                leading: const Icon(Icons.password),
                title: const Text('Change my PIN'),
                subtitle: const Text('Update the PIN you sign in with'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _changePin(context, ref),
              ),
              if (isAdmin) ...[
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.nightlight_round),
                  title: const Text('Night audit'),
                  subtitle: const Text(
                    'Post room charges for every night stayed (idempotent)',
                  ),
                  trailing: const Icon(Icons.play_arrow),
                  onTap: () => _runNightAudit(context, ref),
                ),
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('Audit log'),
                  subtitle: const Text('Who changed what — guests, bookings, payments'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/audit-log'),
                ),
              ],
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
    final prefix = TextEditingController(text: p.invoicePrefix);
    // Live GSTIN validation: shows the exact problem (e.g. wrong check digit)
    // and blocks saving a GSTIN that would fail e-GST validation on invoices.
    final gstinError = ValueNotifier<String?>(null);
    gstin.addListener(() {
      final value = gstin.text.trim();
      if (value.isEmpty) {
        gstinError.value = null;
      } else {
        gstinError.value = GstinValidator.describeProblem(value);
      }
    });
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
            TextField(
              controller: prefix,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                  labelText: 'Invoice prefix (e.g. INV, GP-INV)'),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: gstinError,
              builder: (context, err, _) => TextField(
                controller: gstin,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'GSTIN (15 chars)',
                  errorText: err,
                  helperText: err == null ? 'Format + check digit verified' : null,
                  helperMaxLines: 2,
                ),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ValueListenableBuilder<String?>(
            valueListenable: gstinError,
            builder: (context, err, _) => ElevatedButton(
              onPressed: err == null ? () => Navigator.pop(c, true) : null,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
    );
    gstinError.dispose();
    void disposeAll() {
      name.dispose();
      legal.dispose();
      address.dispose();
      phone.dispose();
      gstin.dispose();
      prefix.dispose();
    }

    if (ok != true) {
      disposeAll();
      return;
    }
    final prefixValue = prefix.text.trim().toUpperCase();
    if (prefixValue.isEmpty ||
        prefixValue.length > 10 ||
        RegExp(r'[^A-Z0-9-]').hasMatch(prefixValue)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Invoice prefix must be 1–10 letters/digits/hyphen')),
        );
      }
      disposeAll();
      return;
    }
    final db = ref.read(dbProvider);
    try {
      await db.updateProperty({
        'name': name.text.trim(),
        'legal_name': legal.text.trim(),
        'address': address.text.trim(),
        'phone': phone.text.trim(),
        'gstin': gstin.text.trim(),
        'invoice_prefix': prefixValue,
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
    disposeAll();
  }

  /// Night audit: post room charges for every night stayed.
  ///
  /// The Postgres function is idempotent, so it is safe to run as often as
  /// you like — running it twice for the same date posts nothing extra.
  Future<void> _runNightAudit(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Run night audit'),
        content: const Text(
          'This posts a room charge for every night stayed by checked-in '
          'guests that has not been charged yet.\n\n'
          'It is safe to run more than once — charges already posted are '
          'never duplicated.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Run')),
        ],
      ),
    );
    if (confirmed != true) return;

    messenger.showSnackBar(const SnackBar(content: Text('Running night audit…')));
    try {
      final posted = await db.runNightAudit();
      messenger.showSnackBar(SnackBar(
        content: Text(posted == 0
            ? 'Night audit complete — no new charges were due'
            : 'Night audit complete — posted $posted room charge${posted == 1 ? '' : 's'}'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Night audit failed: $e')));
    }
  }

  Future<void> _changePin(BuildContext context, WidgetRef ref) async {
    final pin = TextEditingController();
    final confirm = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Change my PIN'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: pin,
              decoration: const InputDecoration(labelText: 'New PIN (min 6 characters)'),
              obscureText: true,
            ),
            TextField(
              controller: confirm,
              decoration: const InputDecoration(labelText: 'Repeat PIN'),
              obscureText: true,
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (pin.text.length < 6) {
                  setState(() => error = 'PIN must be at least 6 characters');
                  return;
                }
                if (pin.text != confirm.text) {
                  setState(() => error = 'PINs do not match');
                  return;
                }
                Navigator.pop(c, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(dbProvider).changeOwnPin(pin.text);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PIN updated — use it next time you sign in')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not change PIN: $e')));
      }
    }
  }
}
