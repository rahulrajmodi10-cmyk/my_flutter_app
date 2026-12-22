import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/app_version.dart';
import '../models/property.dart';
import '../providers/auth_provider.dart';
import '../providers/time_format_provider.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import '../utils/gstin_validator.dart';
import '../widgets/ui_kit.dart';
import '../widgets/update_dialog.dart';

/// Admin settings: property + GST details, room setup. Read-only for
/// receptionists (RLS enforces admin-only writes too).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late Future<Property> _property;

  @override
  void initState() {
    super.initState();
    _property = ref.read(dbProvider).property();
  }

  void _reload() {
    setState(() => _property = ref.read(dbProvider).property());
  }

  @override
  Widget build(BuildContext context) {
    final staff = ref.watch(staffProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: FutureBuilder<Property>(
        future: _property,
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorState(message: '${snap.error}', onRetry: _reload);
          }
          if (!snap.hasData) {
            return const AppLoading(label: 'Loading settings…');
          }
          final p = snap.data!;
          final isAdmin = staff.asData?.value?.isAdmin ?? false;
          final use24Async = ref.watch(timeFormatProvider);
          final gstinOk = GstinValidator.isValid(p.gstin);
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                // Property overview hero card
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: AppColors.gold,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.apartment_rounded,
                              color: AppColors.navy,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    height: 1.15,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  p.legalName,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isAdmin)
                            IconButton(
                              tooltip: 'Edit property',
                              onPressed: () => _editProperty(context, ref, p),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.12,
                                ),
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 19),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        p.address,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _HeroChip(icon: Icons.phone_outlined, label: p.phone),
                          _HeroChip(
                            icon: Icons.verified_outlined,
                            label: p.gstin,
                            color: gstinOk
                                ? const Color(0xFF81C784)
                                : const Color(0xFFFF8A80),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!gstinOk) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'GSTIN problem: ${GstinValidator.describeProblem(p.gstin) ?? 'invalid'}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Card(
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    secondary: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.goldSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        p.gstApplicable
                            ? Icons.receipt_long_rounded
                            : Icons.receipt_outlined,
                        size: 20,
                        color: AppColors.navy,
                      ),
                    ),
                    title: const Text(
                      'GST applicable',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    subtitle: Text(
                      p.gstApplicable
                          ? 'On — invoices show GST, CGST/SGST or IGST'
                          : 'Off — invoices are issued without GST',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    value: p.gstApplicable,
                    onChanged: isAdmin
                        ? (value) => _toggleGst(context, ref, value)
                        : null,
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        _InfoRow(
                          label: 'GST state',
                          value: '${p.stateName} (${p.stateCode})',
                        ),
                        const Divider(height: 18),
                        _InfoRow(
                          label: 'Invoice prefix',
                          value: p.invoicePrefix,
                        ),
                        const Divider(height: 18),
                        _InfoRow(
                          label: 'Check-in / check-out',
                          value: '${p.checkInTime} / ${p.checkOutTime}',
                        ),
                      ],
                    ),
                  ),
                ),
                use24Async.when(
                  data: (use24) => Column(
                    children: [
                      const SizedBox(height: 22),
                      const SectionHeader(
                        title: 'Preferences',
                        subtitle: 'How times appear on receipts and lists',
                      ),
                      const SizedBox(height: 10),
                      _TimeFormatControl(
                        use24: use24,
                        onSelected: (v) => ref
                            .read(timeFormatControllerProvider)
                            .set24Hours(v),
                      ),
                    ],
                  ),
                  loading: () => const SizedBox(height: 12),
                  error: (_, _) => AppErrorState(
                    message: 'Could not load the time-format setting',
                  ),
                ),
                const SizedBox(height: 22),
                const SectionHeader(
                  title: 'Operations',
                  subtitle: 'Manage your property setup',
                ),
                const SizedBox(height: 10),
                _SettingsGroup(
                  children: [
                    _SettingsTile(
                      icon: Icons.meeting_room_outlined,
                      title: 'Rooms & categories',
                      subtitle: 'Add/delete rooms per floor',
                      onTap: () => context.push('/dashboard/rooms-admin'),
                    ),
                    _SettingsTile(
                      icon: Icons.restaurant_outlined,
                      title: 'Extras (food, laundry, …)',
                      subtitle: 'Billable add-ons & their GST rates',
                      onTap: () => context.push('/dashboard/extras-admin'),
                    ),
                    _SettingsTile(
                      icon: Icons.people_outline_rounded,
                      title: 'Staff accounts',
                      subtitle: 'Add staff, change roles, send PIN resets',
                      onTap: () => context.push('/dashboard/staff-admin'),
                    ),
                    _SettingsTile(
                      icon: Icons.password_rounded,
                      title: 'Change my PIN',
                      subtitle: 'Update the PIN you sign in with',
                      onTap: () => _changePin(context, ref),
                      showDivider: false,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const SectionHeader(
                  title: 'About & updates',
                  subtitle: 'App version and update checks',
                ),
                const SizedBox(height: 10),
                _SettingsGroup(
                  children: [
                    _SettingsTile(
                      icon: Icons.system_update_alt_rounded,
                      title: 'Check for updates',
                      subtitle: 'Current version v${AppInfo.version}',
                      trailing: const Icon(
                        Icons.refresh_rounded,
                        color: AppColors.navy,
                      ),
                      onTap: () => _checkForUpdates(context, ref),
                      showDivider: false,
                    ),
                  ],
                ),
                if (isAdmin) ...[
                  const SizedBox(height: 22),
                  const SectionHeader(
                    title: 'Administration',
                    subtitle: 'Night audit & audit trail',
                  ),
                  const SizedBox(height: 10),
                  _SettingsGroup(
                    children: [
                      _SettingsTile(
                        icon: Icons.nightlight_round,
                        title: 'Night audit',
                        subtitle: 'Post room charges for every night stayed (idempotent)',
                        trailing: const Icon(
                          Icons.play_circle_outline_rounded,
                          color: AppColors.navy,
                        ),
                        onTap: () => _runNightAudit(context, ref),
                      ),
                      _SettingsTile(
                        icon: Icons.history_rounded,
                        title: 'Audit log',
                        subtitle:
                            'Who changed what — guests, bookings, payments',
                        onTap: () => context.push('/dashboard/audit-log'),
                        showDivider: false,
                      ),
                    ],
                  ),
                ],
                if (!isAdmin) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 20,
                          color: AppColors.textMuted,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'You are signed in as receptionist — admin rights needed to change settings.',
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
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _toggleGst(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    try {
      await ref.read(dbProvider).updateProperty({'gst_applicable': value});
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              value
                  ? 'GST turned on — invoices will include GST'
                  : 'GST turned off — invoices will be issued without GST',
            ),
          ),
        );
      }
      _reload();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update GST setting: $e')),
        );
      }
    }
  }

  Future<void> _checkForUpdates(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Checking for updates…'),
        duration: Duration(seconds: 2),
      ),
    );
    try {
      final update = await ref.read(updateServiceProvider).checkForUpdate();
      if (!context.mounted) return;
      if (update == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('You are on the latest version')),
        );
        return;
      }
      await showUpdateDialog(context, update);
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Update check failed: $e')),
      );
    }
  }

  Future<void> _editProperty(
    BuildContext context,
    WidgetRef ref,
    Property p,
  ) async {
    final name = TextEditingController(text: p.name);
    final legal = TextEditingController(text: p.legalName);
    final address = TextEditingController(text: p.address);
    final phone = TextEditingController(text: p.phone);
    final gstin = TextEditingController(text: p.gstin);
    final prefix = TextEditingController(text: p.invoicePrefix);
    var gstValue = p.gstApplicable;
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
      builder: (c) => StatefulBuilder(
        builder: (c, setDialogState) => AlertDialog(
          title: const Text('Edit property'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Hotel name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: legal,
                  decoration: const InputDecoration(
                    labelText: 'Legal name (on invoices)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: address,
                  decoration: const InputDecoration(labelText: 'Address'),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phone,
                  decoration: const InputDecoration(labelText: 'Phone'),
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: prefix,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Invoice prefix (e.g. INV, GP-INV)',
                  ),
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<String?>(
                  valueListenable: gstinError,
                  builder: (context, err, _) => TextField(
                    controller: gstin,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'GSTIN (15 chars)',
                      errorText: err,
                      helperText: err == null
                          ? 'Format + check digit verified'
                          : null,
                      helperMaxLines: 2,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('GST applicable'),
                  subtitle: const Text('Off issues invoices without GST'),
                  value: gstValue,
                  onChanged: (v) => setDialogState(() => gstValue = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: gstinError,
              builder: (context, err, _) => ElevatedButton(
                onPressed: err == null ? () => Navigator.pop(c, true) : null,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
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
            content: Text('Invoice prefix must be 1–10 letters/digits/hyphen'),
          ),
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
        'gst_applicable': gstValue,
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saved — reopen Settings to see changes'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Save failed: $e')));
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
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Run'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    messenger.showSnackBar(
      const SnackBar(content: Text('Running night audit…')),
    );
    try {
      final posted = await db.runNightAudit();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            posted == 0
                ? 'Night audit complete — no new charges were due'
                : 'Night audit complete — posted $posted room charge${posted == 1 ? '' : 's'}',
          ),
        ),
      );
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
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pin,
                decoration: const InputDecoration(
                  labelText: 'New PIN (min 6 characters)',
                ),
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
                  child: Text(
                    error!,
                    style: const TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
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
          const SnackBar(
            content: Text('PIN updated — use it next time you sign in'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not change PIN: $e')));
      }
    }
  }
}

class _HeroChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _HeroChip({required this.icon, required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? Colors.white70;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: c),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textMuted,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
      ],
    );
  }
}

class _TimeFormatControl extends StatelessWidget {
  final bool use24;
  final ValueChanged<bool> onSelected;

  const _TimeFormatControl({required this.use24, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.goldSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.access_time_rounded,
                size: 20,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Time format',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    use24 ? '24-hour (HH:mm)' : '12-hour (h:mm a)',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            ToggleButtons(
              isSelected: [!use24, use24],
              onPressed: (i) => onSelected(i == 1),
              constraints: const BoxConstraints(minWidth: 58, minHeight: 36),
              borderRadius: BorderRadius.circular(10),
              children: const [Text('12h'), Text('24h')],
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  final List<Widget> children;

  const _SettingsGroup({required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(child: Column(children: children));
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool showDivider;

  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.goldSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: AppColors.navy),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                trailing ??
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textMuted,
                    ),
              ],
            ),
          ),
        ),
        if (showDivider) const Divider(height: 1, indent: 66, endIndent: 14),
      ],
    );
  }
}
