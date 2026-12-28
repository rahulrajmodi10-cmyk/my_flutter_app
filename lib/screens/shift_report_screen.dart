import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../models/day_book.dart';
import '../providers/auth_provider.dart';
import '../providers/time_format_provider.dart';
import '../services/shift_report_service.dart';
import '../theme/app_theme.dart';
import '../utils/payment_method.dart';
import '../utils/share_pdf.dart';
import '../utils/time_format.dart';
import '../widgets/ui_kit.dart';

/// 12-hour shift report. Opening and closing times are editable and always
/// exactly 12 hours apart. Figures reload live from Supabase on every change.
class ShiftReportScreen extends ConsumerStatefulWidget {
  const ShiftReportScreen({super.key});

  @override
  ConsumerState<ShiftReportScreen> createState() => _ShiftReportScreenState();
}

class _ShiftReportScreenState extends ConsumerState<ShiftReportScreen> {
  late DateTime _start;
  Future<ShiftReportData>? _future;
  bool _sharing = false;
  bool _savingCash = false;

  DateTime get _end => _start.add(const Duration(hours: 12));

  @override
  void initState() {
    super.initState();
    _start = ShiftReportService.defaultShiftStart(DateTime.now());
    _future = _load();
  }

  Future<ShiftReportData> _load() =>
      ShiftReportService(ref.read(dbProvider)).load(from: _start, to: _end);

  void _reload() => setState(() => _future = _load());

  void _setStart(DateTime start) {
    setState(() {
      _start = DateTime(start.year, start.month, start.day, start.hour, start.minute);
      _future = _load();
    });
  }

  void _setEnd(DateTime end) {
    _setStart(end.subtract(const Duration(hours: 12)));
  }

  void _dayShift() {
    final now = DateTime.now();
    _setStart(DateTime(now.year, now.month, now.day, 8));
  }

  void _nightShift() {
    final now = DateTime.now();
    final base = now.hour < 8 ? now.subtract(const Duration(days: 1)) : now;
    _setStart(DateTime(base.year, base.month, base.day, 20));
  }

  Future<void> _pickBoundary(bool isOpening) async {
    final initial = isOpening ? _start : _end;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    );
    if (pickedTime == null || !mounted) return;
    final picked = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    if (isOpening) {
      _setStart(picked);
    } else {
      _setEnd(picked);
    }
  }

  Future<void> _share(ShiftReportData data, bool use24) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final db = ref.read(dbProvider);
      final property = await db.property();
      final bytes = await ShiftReportService(db).buildPdf(
        property: property,
        data: data,
        use24: use24,
      );
      final label =
          '${DateFormat('yyyy-MM-dd-HHmm').format(data.from)}-to-${DateFormat('HHmm').format(data.to)}';
      final filename = 'shift-report-$label.pdf';
      if (kIsWeb) {
        await Printing.sharePdf(bytes: bytes, filename: filename);
      } else {
        await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: '12-Hour Shift Report',
        );
        try {
          await sharePdf(
            bytes,
            filename,
            text: '12-Hour Shift Report — ${TimeFormat.format(data.from, use24: use24)}',
          );
        } catch (_) {
          // Sharing is a convenience; the PDF was already printed.
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not share shift report: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  /// Save the counted closing cash for this shift's date so the next shift's
  /// opening cash is up to date.
  Future<void> _saveClosingCash(ShiftReportData data) async {
    final book = data.dayBook;
    final controller = TextEditingController(
      text: book.cashHandover == null
          ? data.expectedClosing.toStringAsFixed(0)
          : data.closingCash.toStringAsFixed(0),
    );
    final value = await showDialog<double>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Save closing cash'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Expected closing: ₹${data.expectedClosing.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Counted closing cash (₹)',
                prefixText: '₹ ',
              ),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(controller.text.trim().replaceAll(',', ''));
              if (v != null && v >= 0) Navigator.pop(c, v);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    setState(() => _savingCash = true);
    try {
      await ref.read(dbProvider).saveCashHandover(
            date: DateTime(data.from.year, data.from.month, data.from.day),
            openingCash: data.openingCash,
            cashCollected: book.totals.cashCollected,
            cashExpenses: book.totals.cashSpent,
            countedClosing: value,
            handoverAmount: book.cashHandover?.handoverAmount ?? value,
            gstApplicable: book.gstApplicable,
            note: book.cashHandover?.note,
          );
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Closing cash saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save closing cash: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingCash = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final use24 = ref.watch(timeFormatProvider).asData?.value ?? false;
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final future = _future;

    return Scaffold(
      appBar: AppBar(
        title: const Text('12-hour shift report'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _reload,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            _ShiftHero(
              from: _start,
              to: _end,
              use24: use24,
              onOpening: () => _pickBoundary(true),
              onClosing: () => _pickBoundary(false),
              onDay: _dayShift,
              onNight: _nightShift,
              onShare: _sharing ? null : () async {
                final data = await future;
                if (mounted && data != null) await _share(data, use24);
              },
              sharing: _sharing,
            ),
            const SizedBox(height: 12),
            if (future == null)
              const AppLoading(label: 'Loading shift report…')
            else
              FutureBuilder<ShiftReportData>(
                future: future,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return AppErrorState(
                      message: '${snap.error}',
                      onRetry: _reload,
                    );
                  }
                  if (!snap.hasData) {
                    return const AppLoading(label: 'Reconciling the shift…');
                  }
                  final data = snap.data!;
                  final book = data.dayBook;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!book.reconciled)
                        _IssueCard(issues: book.issues),
                      if (!book.reconciled) const SizedBox(height: 10),
                      _CashCard(
                        data: data,
                        inr: inr,
                        saving: _savingCash,
                        onSave: () => _saveClosingCash(data),
                      ),
                      const SizedBox(height: 10),
                      _Section(
                        title: 'Collections & expenses',
                        trailing: 'Net ${inr.format(book.totals.net)}',
                        children: [
                          _StatRow(
                            label: 'Total collection',
                            value: inr.format(book.totals.collectionTotal),
                            icon: Icons.payments_outlined,
                            color: AppColors.success,
                          ),
                          _StatRow(
                            label: 'Total expenses',
                            value: inr.format(book.totals.expenseTotal),
                            icon: Icons.receipt_long_outlined,
                            color: AppColors.cleaning,
                          ),
                          _StatRow(
                            label: 'Net for the shift',
                            value: inr.format(book.totals.net),
                            icon: Icons.account_balance_wallet_outlined,
                            color: AppColors.navy,
                          ),
                          const Divider(height: 16),
                          for (final m in PaymentMethod.all)
                            if (book.totals.collectionFor(m) > 0 ||
                                book.totals.expenseFor(m) > 0)
                              _StatRow(
                                label: '${PaymentMethod.label(m)} (in / out)',
                                value:
                                    '${inr.format(book.totals.collectionFor(m))} / '
                                    '${inr.format(book.totals.expenseFor(m))}',
                                icon: PaymentMethod.icon(m),
                                color: PaymentMethod.color(m),
                              ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _Section(
                        title: 'Operations',
                        trailing:
                            '${data.occupiedRooms}/${data.totalRooms} occupied',
                        children: [
                          _StatRow(
                            label: 'Arrivals',
                            value: '${book.arrivals}',
                            icon: Icons.flight_land_rounded,
                            color: AppColors.success,
                          ),
                          _StatRow(
                            label: 'Departures',
                            value: '${book.departures}',
                            icon: Icons.flight_takeoff_rounded,
                            color: AppColors.cleaning,
                          ),
                          _StatRow(
                            label: 'In-house guests',
                            value: '${book.inHouse}',
                            icon: Icons.hotel_class_outlined,
                            color: AppColors.info,
                          ),
                          _StatRow(
                            label: 'Charges posted',
                            value:
                                '${book.chargesPosted} (${inr.format(book.chargesAmount)})',
                            icon: Icons.post_add_rounded,
                            color: AppColors.navy,
                          ),
                          _StatRow(
                            label: 'Receipts recorded',
                            value: '${book.receipts.length}',
                            icon: Icons.receipt_long_outlined,
                            color: AppColors.goldInk,
                          ),
                          _StatRow(
                            label: 'Expenses recorded',
                            value: '${book.expenseEntries.length}',
                            icon: Icons.money_off_outlined,
                            color: AppColors.danger,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _EntrySection(
                        title: 'Receipts',
                        entries: book.receipts,
                        inr: inr,
                        use24: use24,
                        color: AppColors.success,
                      ),
                      const SizedBox(height: 10),
                      _EntrySection(
                        title: 'Expenses',
                        entries: book.expenseEntries,
                        inr: inr,
                        use24: use24,
                        color: AppColors.cleaning,
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ShiftHero extends StatelessWidget {
  final DateTime from;
  final DateTime to;
  final bool use24;
  final VoidCallback onOpening;
  final VoidCallback onClosing;
  final VoidCallback onDay;
  final VoidCallback onNight;
  final VoidCallback? onShare;
  final bool sharing;

  const _ShiftHero({
    required this.from,
    required this.to,
    required this.use24,
    required this.onOpening,
    required this.onClosing,
    required this.onDay,
    required this.onNight,
    required this.onShare,
    required this.sharing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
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
              const Icon(Icons.schedule_rounded, color: AppColors.gold, size: 21),
              const SizedBox(width: 8),
              const Text(
                '12-HOUR SHIFT REPORT',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _BoundaryButton(
                  label: 'OPENING',
                  value: TimeFormat.format(from, use24: use24),
                  onTap: onOpening,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(Icons.arrow_forward_rounded, color: AppColors.gold),
              ),
              Expanded(
                child: _BoundaryButton(
                  label: 'CLOSING',
                  value: TimeFormat.format(to, use24: use24),
                  onTap: onClosing,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PresetChip(label: 'Day shift 8–8', onTap: onDay),
              _PresetChip(label: 'Night shift 8–8', onTap: onNight),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: onShare,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.gold,
              foregroundColor: AppColors.navy,
              minimumSize: const Size.fromHeight(44),
            ),
            icon: sharing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_rounded),
            label: Text(sharing ? 'Preparing PDF…' : 'Share / print PDF'),
          ),
        ],
      ),
    );
  }
}

class _BoundaryButton extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;
  const _BoundaryButton({
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: AppColors.goldInk,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const Spacer(),
                  const Icon(Icons.edit_rounded,
                      color: Colors.white70, size: 14),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _PresetChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
      backgroundColor: Colors.white.withValues(alpha: 0.12),
      side: BorderSide.none,
      labelStyle: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _IssueCard extends StatelessWidget {
  final List<String> issues;
  const _IssueCard({required this.issues});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  color: AppColors.warning, size: 18),
              const SizedBox(width: 8),
              Text(
                '${issues.length} reconciliation issue${issues.length == 1 ? '' : 's'}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final issue in issues)
            Text('• $issue',
                style: const TextStyle(fontSize: 12, color: AppColors.navy)),
        ],
      ),
    );
  }
}

class _CashCard extends StatelessWidget {
  final ShiftReportData data;
  final NumberFormat inr;
  final bool saving;
  final VoidCallback onSave;

  const _CashCard({
    required this.data,
    required this.inr,
    required this.saving,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final h = data.dayBook.cashHandover;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Opening & closing cash',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                ),
                StatusPill(
                  label: h == null ? 'Not saved' : 'Saved',
                  color: h == null ? AppColors.textMuted : AppColors.success,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _StatRow(
              label: 'Opening cash',
              value: inr.format(data.openingCash),
              icon: Icons.login_rounded,
              color: AppColors.info,
            ),
            _StatRow(
              label: 'Cash collected',
              value: inr.format(data.dayBook.totals.cashCollected),
              icon: Icons.payments_outlined,
              color: AppColors.success,
            ),
            _StatRow(
              label: 'Cash expenses',
              value: inr.format(data.dayBook.totals.cashSpent),
              icon: Icons.money_off_outlined,
              color: AppColors.danger,
            ),
            _StatRow(
              label: 'Expected closing',
              value: inr.format(data.expectedClosing),
              icon: Icons.calculate_outlined,
              color: AppColors.navy,
            ),
            if (h != null) ...[
              _StatRow(
                label: 'Counted closing',
                value: inr.format(data.closingCash),
                icon: Icons.check_circle_outline,
                color: AppColors.success,
              ),
              _StatRow(
                label: 'Handed to owner',
                value: inr.format(h.handoverAmount),
                icon: Icons.account_balance_wallet_outlined,
                color: AppColors.goldInk,
              ),
              if (h.note.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Text(
                    'Note: ${h.note.trim()}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: saving ? null : onSave,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: Text(
                saving ? 'Saving…' : 'Save counted closing cash',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String? trailing;
  final List<Widget> children;

  const _Section({
    required this.title,
    this.trailing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                ),
                if (trailing != null)
                  Text(
                    trailing!,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMuted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _StatRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.navy,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}

class _EntrySection extends StatelessWidget {
  final String title;
  final List<DayBookEntry> entries;
  final NumberFormat inr;
  final bool use24;
  final Color color;

  const _EntrySection({
    required this.title,
    required this.entries,
    required this.inr,
    required this.use24,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: '$title (${entries.length})',
      children: entries.isEmpty
          ? [
              Text(
                'No $title.toLowerCase() recorded in this shift.',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
            ]
          : [
              for (var i = 0; i < entries.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, indent: 4, endIndent: 4),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      PaymentMethod.icon(entries[i].method),
                      color: color,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    entries[i].title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    '${TimeFormat.time(entries[i].at, use24: use24)} · '
                    '${entries[i].subtitle} · ${entries[i].methodLabel}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Text(
                    inr.format(entries[i].amount),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
              ],
            ],
    );
  }
}
