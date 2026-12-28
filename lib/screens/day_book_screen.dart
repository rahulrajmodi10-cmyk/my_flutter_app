import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../models/day_book.dart';
import '../providers/auth_provider.dart';
import '../providers/time_format_provider.dart';
import '../services/day_book_report_service.dart';
import '../services/day_book_service.dart';
import '../theme/app_theme.dart';
import '../utils/payment_method.dart';
import '../utils/share_pdf.dart';
import '../utils/time_format.dart';
import '../widgets/ui_kit.dart';

/// Hotel Day Book: an auto-reconciled closing report for one calendar day.
/// Shows collections by mode, expenses, cash movement and the underlying
/// receipt/expense lines, and can share the same figures as a PDF.
class DayBookScreen extends ConsumerStatefulWidget {
  final DateTime? initialDate;

  const DayBookScreen({super.key, this.initialDate});

  @override
  ConsumerState<DayBookScreen> createState() => _DayBookScreenState();
}

class _DayBookScreenState extends ConsumerState<DayBookScreen> {
  late DateTime _date;
  Future<DayBookData>? _future;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    final d = widget.initialDate ?? DateTime.now();
    _date = DateTime(d.year, d.month, d.day);
    _future = _load();
  }

  Future<DayBookData> _load() =>
      DayBookService(ref.read(dbProvider)).load(_date);

  void _reload() => setState(() => _future = _load());

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() {
        _date = DateTime(picked.year, picked.month, picked.day);
        _future = _load();
      });
    }
  }

  Future<void> _share(DayBookData data) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final db = ref.read(dbProvider);
      final property = await db.property();
      final use24 = await ref.read(timeFormatProvider.future);
      final bytes = await DayBookReportService().build(
        property: property,
        data: data,
        use24: use24,
      );
      final filename = 'day-book-${DayBookService.isoDay(data.date)}.pdf';
      if (kIsWeb) {
        await Printing.sharePdf(bytes: bytes, filename: filename);
      } else {
        await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: 'Day Book — ${DateFormat('d MMM yyyy').format(data.date)}',
        );
        try {
          await sharePdf(
            bytes,
            filename,
            text: 'Day Book — ${DateFormat('d MMM yyyy').format(data.date)}',
          );
        } catch (_) {
          // Sharing is a convenience; the PDF was already printed.
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not share Day Book: $e')));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final use24 = ref.watch(timeFormatProvider).asData?.value ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Day Book'),
        actions: [
          IconButton(
            tooltip: '12-hour shift report',
            onPressed: () => context.push('/dashboard/shift-report'),
            icon: const Icon(Icons.timelapse_rounded),
          ),
          IconButton(
            tooltip: 'Pick date',
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: FutureBuilder<DayBookData>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) {
              return AppErrorState(message: '${snap.error}', onRetry: _reload);
            }
            if (!snap.hasData) {
              return const AppLoading(label: 'Reconciling the day…');
            }
            final data = snap.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
              children: [
                _DateHero(
                  data: data,
                  use24: use24,
                  onPick: _pickDate,
                  onShare: _sharing ? null : () => _share(data),
                  sharing: _sharing,
                ),
                const SizedBox(height: 10),
                _ReconciliationCard(data),
                const SizedBox(height: 10),
                _SummaryCard(data: data, inr: inr),
                const SizedBox(height: 10),
                _CashHandoverCard(
                  key: ValueKey(
                    'cash-${data.date.toIso8601String()}-${data.cashHandover?.updatedAt?.millisecondsSinceEpoch}-${data.cashHandover?.handoverAmount}',
                  ),
                  data: data,
                  inr: inr,
                  onSaved: _reload,
                ),
                const SizedBox(height: 10),
                _MethodBreakdown(data: data, inr: inr),
                const SizedBox(height: 10),
                _OperationsCard(data: data, inr: inr),
                const SizedBox(height: 10),
                _EntryList(
                  title: 'Receipts',
                  subtitle: '${data.receipts.length} recorded',
                  icon: Icons.payments_outlined,
                  color: AppColors.success,
                  entries: data.receipts,
                  inr: inr,
                  use24: use24,
                ),
                const SizedBox(height: 10),
                _EntryList(
                  title: 'Expenses',
                  subtitle: '${data.expenseEntries.length} recorded',
                  icon: Icons.receipt_long_outlined,
                  color: AppColors.cleaning,
                  entries: data.expenseEntries,
                  inr: inr,
                  use24: use24,
                ),
                const SizedBox(height: 14),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'Cash movement = cash collected − cash spent. Use the cash '
                    'handover card above to record the physical opening and '
                    'closing count for the day.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DateHero extends StatelessWidget {
  final DayBookData data;
  final bool use24;
  final VoidCallback onPick;
  final VoidCallback? onShare;
  final bool sharing;

  const _DateHero({
    required this.data,
    required this.use24,
    required this.onPick,
    required this.onShare,
    required this.sharing,
  });

  @override
  Widget build(BuildContext context) {
    final date = data.date;
    final reconciled = data.reconciled;
    final issues = data.issues.length;
    final isToday = DateUtils.isSameDay(date, DateTime.now());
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
              const Icon(
                Icons.menu_book_rounded,
                color: AppColors.gold,
                size: 22,
              ),
              const SizedBox(width: 8),
              const Text(
                'DAILY CLOSING REPORT',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isToday ? 'Today' : DateFormat('EEEE, d MMMM yyyy').format(date),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                reconciled
                    ? Icons.verified_rounded
                    : Icons.warning_amber_rounded,
                color: reconciled ? AppColors.gold : Colors.orangeAccent,
                size: 15,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  reconciled
                      ? 'Auto-reconciled — no mismatches'
                      : '$issues reconciliation issue${issues == 1 ? '' : 's'} to review',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.schedule_rounded,
                    color: AppColors.gold, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Opening ${TimeFormat.format(data.openingAt ?? DateTime(date.year, date.month, date.day), use24: use24)}'
                    '  →  Closing ${TimeFormat.format(data.closingAt ?? DateTime(date.year, date.month, date.day).add(const Duration(days: 1)), use24: use24)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (data.firstActivity != null) ...[
            const SizedBox(height: 5),
            Text(
              'First entry ${TimeFormat.format(data.firstActivity!, use24: use24)}'
              '  ·  Last entry ${TimeFormat.format(data.lastActivity!, use24: use24)}',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onPick,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  icon: const Icon(Icons.calendar_month, size: 17),
                  label: const Text('Change date'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onShare,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.gold,
                    foregroundColor: AppColors.navy,
                  ),
                  icon: sharing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.share_rounded, size: 17),
                  label: Text(sharing ? 'Preparing…' : 'Share report'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReconciliationCard extends StatelessWidget {
  final DayBookData data;

  const _ReconciliationCard(this.data);

  @override
  Widget build(BuildContext context) {
    final ok = data.reconciled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  ok ? Icons.check_circle_outline : Icons.error_outline,
                  color: ok ? AppColors.success : Colors.orange,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  ok
                      ? 'Auto reconciliation passed'
                      : 'Auto reconciliation findings',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (ok)
              const Text(
                'Receipt totals match the payment ledger, expense totals match '
                'the expense ledger, receipt numbers are unique and all payment '
                'methods are recognised.',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final issue in data.issues)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 15,
                            color: Colors.orange,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              issue,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final DayBookData data;
  final NumberFormat inr;

  const _SummaryCard({required this.data, required this.inr});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Closing position',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 6),
            _Metric(
              label: 'Total collection',
              value: inr.format(data.totals.collectionTotal),
              icon: Icons.payments_rounded,
              color: AppColors.success,
            ),
            _Metric(
              label: 'Total expenses',
              value: inr.format(data.totals.expenseTotal),
              icon: Icons.trending_down_rounded,
              color: AppColors.danger,
            ),
            _Metric(
              label: 'Net for the day',
              value: inr.format(data.totals.net),
              icon: Icons.account_balance_wallet_outlined,
              color: data.totals.net >= 0 ? AppColors.navy : AppColors.danger,
            ),
            const Divider(height: 16),
            _Metric(
              label: 'Cash collected',
              value: inr.format(data.totals.cashCollected),
              icon: Icons.money,
              color: AppColors.success,
            ),
            _Metric(
              label: 'Cash spent',
              value: inr.format(data.totals.cashSpent),
              icon: Icons.money_off,
              color: AppColors.danger,
            ),
            _Metric(
              label: 'Cash movement',
              value: inr.format(data.totals.cashMovement),
              icon: Icons.currency_exchange_rounded,
              color: AppColors.gold,
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _Metric({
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
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 17),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.navyLight,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}

class _MethodBreakdown extends StatelessWidget {
  final DayBookData data;
  final NumberFormat inr;

  const _MethodBreakdown({required this.data, required this.inr});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'By payment mode',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: const [
                Expanded(child: SizedBox()),
                SizedBox(
                  width: 92,
                  child: Text(
                    'In',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: Text(
                    'Out',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: Text(
                    'Net',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
            for (final m in PaymentMethod.all)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(
                            PaymentMethod.icon(m),
                            size: 16,
                            color: PaymentMethod.color(m),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            PaymentMethod.label(m),
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.navy,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 92,
                      child: Text(
                        inr.format(data.totals.collectionFor(m)),
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    SizedBox(
                      width: 92,
                      child: Text(
                        inr.format(data.totals.expenseFor(m)),
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    SizedBox(
                      width: 92,
                      child: Text(
                        inr.format(data.totals.netFor(m)),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const Divider(height: 14),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Total',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: Text(
                    inr.format(data.totals.collectionTotal),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: Text(
                    inr.format(data.totals.expenseTotal),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: Text(
                    inr.format(data.totals.net),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OperationsCard extends StatelessWidget {
  final DayBookData data;
  final NumberFormat inr;

  const _OperationsCard({required this.data, required this.inr});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Operations that day',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 4),
            _Metric(
              label: 'Arrivals',
              value: '${data.arrivals}',
              icon: Icons.flight_land_rounded,
              color: AppColors.success,
            ),
            _Metric(
              label: 'Departures',
              value: '${data.departures}',
              icon: Icons.flight_takeoff_rounded,
              color: AppColors.cleaning,
            ),
            _Metric(
              label: 'In-house (now)',
              value: '${data.inHouse}',
              icon: Icons.hotel_rounded,
              color: AppColors.info,
            ),
            _Metric(
              label: 'Billed to folios',
              value:
                  '${data.chargesPosted} · ${inr.format(data.chargesAmount)}',
              icon: Icons.receipt_long_rounded,
              color: AppColors.navyLight,
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(44, 2, 0, 2),
              child: Text(
                'Room nights and extras added to guest bills — not cash '
                'received. Cash collected is under Receipts.',
                style: TextStyle(fontSize: 11, color: AppColors.navyLight),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashHandoverCard extends ConsumerStatefulWidget {
  final DayBookData data;
  final NumberFormat inr;
  final VoidCallback onSaved;

  const _CashHandoverCard({
    super.key,
    required this.data,
    required this.inr,
    required this.onSaved,
  });

  @override
  ConsumerState<_CashHandoverCard> createState() => _CashHandoverCardState();
}

class _CashHandoverCardState extends ConsumerState<_CashHandoverCard> {
  late final TextEditingController _opening;
  late final TextEditingController _counted;
  late final TextEditingController _handover;
  late final TextEditingController _note;
  late bool _gstApplicable;
  bool _saving = false;
  bool _savingGst = false;

  DayBookData get data => widget.data;

  @override
  void initState() {
    super.initState();
    final h = data.cashHandover;
    _opening = TextEditingController(
      text: _amountText(h?.openingCash ?? data.suggestedOpeningCash),
    );
    _counted = TextEditingController(
      text: h == null ? '' : _amountText(h.countedClosing),
    );
    _handover = TextEditingController(
      text: h == null ? '' : _amountText(h.handoverAmount),
    );
    _note = TextEditingController(text: h?.note ?? '');
    _gstApplicable = data.gstApplicable;
  }

  @override
  void dispose() {
    _opening.dispose();
    _counted.dispose();
    _handover.dispose();
    _note.dispose();
    super.dispose();
  }

  static String _amountText(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2);
  }

  static double _parse(TextEditingController controller) {
    final text = controller.text.trim().replaceAll(',', '');
    if (text.isEmpty) return 0;
    return double.tryParse(text) ?? 0;
  }

  double get _expectedClosing =>
      _parse(_opening) + data.totals.cashCollected - data.totals.cashSpent;

  Future<void> _toggleGst(bool value) async {
    if (_savingGst) return;
    setState(() => _savingGst = true);
    try {
      await ref.read(dbProvider).updateProperty({'gst_applicable': value});
      if (!mounted) return;
      setState(() => _gstApplicable = value);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            value
                ? 'GST turned on — invoices will include GST'
                : 'GST turned off — invoices will be issued without GST',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not change GST setting: $e')),
      );
    } finally {
      if (mounted) setState(() => _savingGst = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final opening = _parse(_opening);
    final counted = _parse(_counted);
    final handover = _handover.text.trim().isEmpty
        ? (counted > 0 ? counted : _expectedClosing)
        : _parse(_handover);
    if (opening < 0 || counted < 0 || handover < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Amounts cannot be negative')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(dbProvider)
          .saveCashHandover(
            date: data.date,
            openingCash: opening,
            cashCollected: data.totals.cashCollected,
            cashExpenses: data.totals.cashSpent,
            countedClosing: counted,
            handoverAmount: handover,
            gstApplicable: _gstApplicable,
            note: _note.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Cash handover saved')));
      widget.onSaved();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not save handover: $e\n'
            'Run 12_cash_handover.sql in the Supabase SQL editor if not applied yet.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = ref.watch(staffProvider);
    final isAdmin = staff.asData?.value?.isAdmin ?? false;
    final inr = widget.inr;
    final saved = data.cashHandover;
    final expected = _expectedClosing;
    final hasCounted = _counted.text.trim().isNotEmpty;
    final counted = _parse(_counted);
    final difference = counted - expected;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.goldSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.payments_outlined,
                    size: 20,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Cash handover to owner',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        saved?.updatedAt == null
                            ? 'Record daily opening and closing cash'
                            : 'Last saved ${DateFormat('d MMM, h:mm a').format(saved!.updatedAt!.toLocal())}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _opening,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Opening cash (₹)',
                helperText: 'Prefilled from previous day closing if available',
              ),
            ),
            const SizedBox(height: 12),
            _Metric(
              label: 'Cash collected',
              value: inr.format(data.totals.cashCollected),
              icon: Icons.money,
              color: AppColors.success,
            ),
            _Metric(
              label: 'Cash spent',
              value: inr.format(data.totals.cashSpent),
              icon: Icons.money_off,
              color: AppColors.danger,
            ),
            _Metric(
              label: 'Expected closing',
              value: inr.format(expected),
              icon: Icons.calculate_outlined,
              color: AppColors.navy,
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _counted,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Counted closing cash (₹)',
                helperText: 'Physical cash in the till at closing',
              ),
            ),
            if (hasCounted)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(
                      difference.abs() < 0.01
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_rounded,
                      size: 16,
                      color: difference.abs() < 0.01
                          ? AppColors.success
                          : AppColors.danger,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      difference.abs() < 0.01
                          ? 'Matches expected closing'
                          : '${difference > 0 ? 'Excess' : 'Short'} ${inr.format(difference.abs())}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: difference.abs() < 0.01
                            ? AppColors.success
                            : AppColors.danger,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _handover,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Cash handed to owner (₹)',
                helperText: 'Leave blank to use counted closing',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'e.g. owner collected cash at 10 PM',
              ),
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: AppColors.goldSoft.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
              ),
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
                secondary: Icon(
                  _gstApplicable
                      ? Icons.receipt_long_rounded
                      : Icons.receipt_outlined,
                  color: AppColors.navy,
                  size: 21,
                ),
                title: const Text(
                  'GST applicable',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                subtitle: Text(
                  _gstApplicable
                      ? 'On — invoices include GST'
                      : 'Off — invoices issued without GST',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
                value: _gstApplicable,
                onChanged: isAdmin && !_savingGst ? _toggleGst : null,
              ),
            ),
            if (!isAdmin)
              const Padding(
                padding: EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  'Only an admin can switch GST on/off.',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_rounded, size: 18),
                label: Text(
                  _saving
                      ? 'Saving…'
                      : (saved == null
                            ? 'Save cash handover'
                            : 'Update cash handover'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryList extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final List<DayBookEntry> entries;
  final NumberFormat inr;
  final bool use24;

  const _EntryList({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.entries,
    required this.inr,
    required this.use24,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                const Spacer(),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No $title.toLowerCase() recorded on this day.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
              )
            else
              for (final e in entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: PaymentMethod.color(e.method)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          PaymentMethod.icon(e.method),
                          size: 17,
                          color: PaymentMethod.color(e.method),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.title,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${TimeFormat.format(e.at, use24: use24)} · ${e.subtitle}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textMuted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        inr.format(e.amount),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: e.isExpense
                              ? AppColors.danger
                              : AppColors.success,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
