import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/staff.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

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
            icon: const Icon(Icons.password_rounded),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: FutureBuilder<List<Staff>>(
        future: _staff,
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorState(message: '${snap.error}', onRetry: _refresh);
          }
          if (!snap.hasData) {
            return const AppLoading(label: 'Loading staff…');
          }
          final list = snap.data!;
          final admins = list.where((s) => s.isAdmin).length;
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.navy, AppColors.navyLight],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.navy.withValues(alpha: 0.22),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppColors.gold,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: const Icon(Icons.groups_rounded,
                            color: AppColors.navy, size: 25),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${list.length} staff member${list.length == 1 ? '' : 's'}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '$admins admin · ${list.length - admins} receptionist',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isAdmin) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.info_outline_rounded,
                            size: 20, color: AppColors.textMuted),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Read-only — only an admin can add staff, change roles or remove access.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                const SectionHeader(
                  title: 'Team members',
                  subtitle: 'Roles and sign-in accounts',
                ),
                const SizedBox(height: 10),
                if (list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: AppEmptyState(
                      icon: Icons.people_outline_rounded,
                      title: 'No staff accounts',
                      message: 'Add your first team member to get started.',
                    ),
                  )
                else
                  for (final s in list) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: s.isAdmin
                                  ? AppColors.navy
                                  : AppColors.goldSoft,
                              child: Text(
                                s.name.isEmpty ? '?' : s.name[0].toUpperCase(),
                                style: TextStyle(
                                  color: s.isAdmin
                                      ? Colors.white
                                      : AppColors.navy,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          s.name,
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (s.id == me?.id) ...[
                                        const SizedBox(width: 6),
                                        const StatusPill(
                                          label: 'You',
                                          color: AppColors.info,
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    s.email,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textMuted,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 7),
                                  StatusPill(
                                    label: s.isAdmin ? 'Admin' : 'Receptionist',
                                    color: s.isAdmin
                                        ? AppColors.navy
                                        : AppColors.cleaning,
                                    icon: s.isAdmin
                                        ? Icons.shield_outlined
                                        : Icons.support_agent_rounded,
                                  ),
                                ],
                              ),
                            ),
                            if (isAdmin)
                              PopupMenuButton<String>(
                                icon: const Icon(
                                  Icons.more_vert_rounded,
                                  color: AppColors.textMuted,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                onSelected: (v) => _onMenu(context, s, v),
                                itemBuilder: (c) => const [
                                  PopupMenuItem(
                                    value: 'role',
                                    child: Text('Change role'),
                                  ),
                                  PopupMenuItem(
                                    value: 'reset',
                                    child: Text('Send PIN reset email'),
                                  ),
                                  PopupMenuItem(
                                    value: 'remove',
                                    child: Text('Remove access'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          );
        },
      ),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: _busy ? null : () => _addStaff(context),
              icon: const Icon(Icons.person_add_alt_1_rounded),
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
              const SizedBox(height: 12),
              TextField(
                controller: email,
                decoration: const InputDecoration(labelText: 'Email (sign-in ID)'),
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pin,
                decoration: const InputDecoration(
                  labelText: 'PIN (min 6 characters)',
                  helperText: 'This is the password they type to sign in',
                ),
                obscureText: true,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: role,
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
            const SizedBox(height: 12),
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

