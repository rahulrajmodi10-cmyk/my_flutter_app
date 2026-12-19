import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/staff.dart';
import '../providers/auth_provider.dart';

/// Admin: create staff accounts, change roles, send PIN resets, remove staff.
///
/// Creating an account registers a Supabase Auth user (email + PIN) and a
/// matching `staff` row. Roles: admin (full access) / receptionist.
class StaffAdminScreen extends ConsumerStatefulWidget {
  const StaffAdminScreen({super.key});

  @override
  ConsumerState<StaffAdminScreen> createState() => _StaffAdminScreenState();
}

class _StaffAdminScreenState extends ConsumerState<StaffAdminScreen> {
  late Future<List<Staff>> _staff;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _staff = _load();
  }

  Future<List<Staff>> _load() async {
    final rows = await ref.read(dbProvider).listStaff();
    return rows.map(Staff.fromJson).toList();
  }

  void _refresh() {
    setState(() => _staff = _load());
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(staffProvider).asData?.value;
    final isAdmin = me?.isAdmin ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff & roles'),
        actions: [
          IconButton(
            tooltip: 'My PIN',
            onPressed: () => _changeOwnPin(context),
            icon: const Icon(Icons.password),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Staff>>(
        future: _staff,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snap.data!;
          final admins = list.where((s) => s.isAdmin).length;
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                Card(
                  margin: const EdgeInsets.all(12),
                  child: ListTile(
                    leading: const Icon(Icons.group),
                    title: Text('${list.length} staff member${list.length == 1 ? '' : 's'}'),
                    subtitle: Text('$admins admin · ${list.length - admins} receptionist'),
                  ),
                ),
                if (!isAdmin)
                  const Card(
                    margin: EdgeInsets.symmetric(horizontal: 12),
                    child: ListTile(
                      leading: Icon(Icons.info_outline),
                      title: Text('Read-only'),
                      subtitle: Text('Only an admin can add staff, change roles or remove access.'),
                    ),
                  ),
                for (final s in list)
                  Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: s.isAdmin ? Colors.indigo : Colors.teal,
                        child: Text(
                          s.name.first.toUpperCase(),
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      title: Text(s.name),
                      subtitle: Text('${s.email}\n${s.id == me?.id ? 'You · ' : ''}PIN set'),
                      isThreeLine: true,
                      trailing: isAdmin
                          ? PopupMenuButton<String>(
                              onSelected: (v) => _onMenu(context, s, v),
                              itemBuilder: (c) => const [
                                PopupMenuItem(value: 'role', child: Text('Change role')),
                                PopupMenuItem(value: 'reset', child: Text('Send PIN reset email')),
                                PopupMenuItem(value: 'remove', child: Text('Remove access')),
                              ],
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: _busy ? null : () => _addStaff(context),
              icon: const Icon(Icons.person_add),
              label: const Text('Add staff'),
            )
          : null,
    );
  }

  Future<void> _onMenu(BuildContext context, Staff s, String action) async {
    final db = ref.read(dbProvider);
    final list = await _staff;
    final adminCount = list.where((x) => x.isAdmin).length;

    // Guard against locking everyone out of staff administration: the last
    // remaining admin cannot be demoted or removed.
    final isLastAdmin = s.isAdmin && adminCount <= 1;

    switch (action) {
      case 'role':
        if (isLastAdmin) {
          if (context.mounted) _toast(context, 'Cannot change the role of the last admin');
          return;
        }
        if (!context.mounted) return;
        final role = await showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text('Role for ${s.name}'),
            children: [
              for (final r in const ['receptionist', 'admin'])
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, r),
                  child: Text('${r[0].toUpperCase()}${r.substring(1)}'
                      '${s.role == r ? ' (current)' : ''}'),
                ),
            ],
          ),
        );
        if (role == null) return;
        try {
          await db.updateStaffRole(s.id, role);
          _refresh();
        } catch (e) {
          if (context.mounted) _toast(context, 'Could not change role: $e');
        }
      case 'reset':
        try {
          await db.sendPinReset(s.email);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('PIN reset link sent to ${s.email}')),
            );
          }
        } catch (e) {
          if (context.mounted) _toast(context, 'Could not send reset email: $e');
        }
      case 'remove':
        if (isLastAdmin) {
          if (context.mounted) {
            _toast(context, 'Cannot remove the last admin — create another admin first');
          }
          return;
        }
        if (!context.mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Remove ${s.name}?'),
            content: const Text(
                'They lose access immediately. The sign-in email still exists in Supabase Auth, but the staff profile is gone.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        );
        if (ok != true) return;
        try {
          await db.removeStaff(s.id);
          _refresh();
        } catch (e) {
          if (context.mounted) _toast(context, 'Could not remove: $e');
        }
    }
  }

  Future<void> _addStaff(BuildContext context) async {
    final name = TextEditingController();
    final email = TextEditingController();
    final pin = TextEditingController();
    String role = 'receptionist';
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Add staff'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Full name'),
              ),
              TextField(
                controller: email,
                decoration: const InputDecoration(labelText: 'Email (sign-in ID)'),
                keyboardType: TextInputType.emailAddress,
              ),
              TextField(
                controller: pin,
                decoration: const InputDecoration(
                  labelText: 'PIN (min 6 characters)',
                  helperText: 'This is the password they type to sign in',
                ),
                obscureText: true,
              ),
              const SizedBox(height: 12),
              DropdownButton<String>(
                value: role,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 'receptionist', child: Text('Receptionist')),
                  DropdownMenuItem(value: 'admin', child: Text('Admin')),
                ],
                onChanged: (v) => setState(() => role = v ?? role),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error!,
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final e = email.text.trim();
                final p = pin.text;
                if (name.text.trim().isEmpty) {
                  setState(() => error = 'Enter a name');
                  return;
                }
                if (!e.contains('@') || !e.contains('.')) {
                  setState(() => error = 'Enter a valid email');
                  return;
                }
                if (p.length < 6) {
                  setState(() => error = 'PIN must be at least 6 characters');
                  return;
                }
                Navigator.pop(c, true);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      await ref.read(dbProvider).createStaff(
            name: name.text.trim(),
            email: email.text.trim(),
            pin: pin.text,
            role: role,
          );
      _refresh();
      if (context.mounted) {
        // The PIN is NOT echoed back — it is shown once, here, and never
        // stored in plain text by the app. Tell the user to pass it on.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${name.text.trim()} created — give them the PIN you just set '
              '(it is not shown again)',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) _toast(context, 'Could not create account: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeOwnPin(BuildContext context) async {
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
      if (context.mounted) _toast(context, 'Could not change PIN: $e');
    }
  }

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// Small helper so the "first letter" avatar works on older Dart SDKs.
extension _FirstLetter on String {
  String get first => isEmpty ? '' : substring(0, 1);
}
