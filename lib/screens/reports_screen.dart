import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:printing/printing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../services/db_service.dart';
import '../utils/payment_method.dart';
import '../theme/app_theme.dart';
import '../utils/share_file.dart';
import '../widgets/ui_kit.dart';

/// Daily reports: arrivals/departures, housekeeping, revenue and outstanding.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  DateTime _date = DateTime.now();
  bool _busy = false;

  Future<String?> _promptExportChoice(BuildContext context) =>
      showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Export CSV'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'payments'),
              child: const Text('Payments — last 30 days'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'expenses'),
              child: const Text('Expenses — last 30 days'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'bookings'),
              child: const Text('Bookings — active + last 30 days'),
            ),
          ],
        ),
      );

  String _csvEscape(String v) => (v.contains(',') ||
          v.contains('"') ||
          v.contains('\n'))
      ? '"${v.replaceAll('"', '""')}"'
      : v;

  String _csvText(List<List<String>> rows) {
    final buf = StringBuffer();
    for (final row in rows) {
      buf.writeln(row.map(_csvEscape).join(','));
    }
    return buf.toString();
  }

  Future<void> _exportCsv(BuildContext context) async {
    if (_busy) return;
    final choice = await _promptExportChoice(context);
    if (choice == null) return;
    setState(() => _busy = true);
    try {
      final db = ref.read(dbProvider);
      final now = DateTime.now();
      final since = now.subtract(const Duration(days: 30));
      final fromIso =
          DateTime(since.year, since.month, since.day).toUtc().toIso8601String();
      final fromDate = DateFormat('yyyy-MM-dd').format(since);
      final dateNow = DateFormat('yyyy-MM-dd').format(now);
      final List<List<String>> rows;
      String filename;
      String emptyMessage;

      if (choice == 'payments') {
        final q = await db.client
            .from('payment')
            .select('receipt_no, paid_at, method, amount')
            .gte('paid_at', fromIso)
            .order('paid_at');
        rows = [['receipt_no', 'date', 'time', 'method', 'amount']];
        for (final p in q) {
          final at = DateTime.parse(p['paid_at'] as String).toLocal();
          rows.add([
            p['receipt_no']?.toString() ?? '',
            DateFormat('yyyy-MM-dd').format(at),
            DateFormat('HH:mm').format(at),
            p['method']?.toString() ?? '',
            (p['amount'] as num).toDouble().toStringAsFixed(2),
          ]);
        }
        filename = 'gphms-payments-$dateNow.csv';
        emptyMessage = 'No payments in the last 30 days';
      } else if (choice == 'expenses') {
        final q = await db.client
            .from('expense')
            .select('incurred_at, category, description, method, amount')
            .gte('incurred_at', fromIso)
            .order('incurred_at');
        rows = [['date', 'category', 'description', 'method', 'amount']];
        for (final e in q) {
          final at = DateTime.parse(e['incurred_at'] as String).toLocal();
          rows.add([
            DateFormat('yyyy-MM-dd').format(at),
            e['category']?.toString() ?? '',
            e['description']?.toString() ?? '',
            e['method']?.toString() ?? '',
            (e['amount'] as num).toDouble().toStringAsFixed(2),
          ]);
        }
        filename = 'gphms-expenses-$dateNow.csv';
        emptyMessage = 'No expenses in the last 30 days';
      } else {
        final q = await db.client
            .from('booking')
            .select(
                'id, check_in, check_out, status, source, rate, adults, room_id, guest_id')
            .neq('status', 'cancelled')
            .or(
                'check_in.gte.$fromDate,check_out.gte.$fromDate,status.eq.booked,status.eq.checked-in')
            .order('check_in', ascending: true)
            .limit(1000);
        final guestIds = q
            .map((b) => b['guest_id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList();
        final roomIds = q
            .map((b) => b['room_id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList();
        final gNames = <String, String>{};
        final rNumbers = <String, String>{};
        if (guestIds.isNotEmpty) {
          final guests = await db.client
              .from('guest')
              .select('id, name')
              .inFilter('id', guestIds);
          for (final g in guests) {
            gNames[g['id'] as String] = g['name']?.toString() ?? '';
          }
        }
        if (roomIds.isNotEmpty) {
          final rooms = await db.client
              .from('room')
              .select('id, number')
              .inFilter('id', roomIds);
          for (final r in rooms) {
            rNumbers[r['id'] as String] = r['number']?.toString() ?? '';
          }
        }
        rows = [[
          'guest', 'room', 'check_in', 'check_out', 'nights', 'status',
          'source', 'rate', 'adults'
        ]];
        for (final b in q) {
          final inDate = DateTime.tryParse(b['check_in'] as String);
          final outDate = DateTime.tryParse(b['check_out'] as String);
          final nights = inDate != null && outDate != null
              ? outDate.difference(inDate).inDays
              : 0;
          rows.add([
            gNames[b['guest_id'] as String] ?? '',
            rNumbers[b['room_id'] as String] ?? '',
            inDate != null ? DateFormat('yyyy-MM-dd').format(inDate) : '',
            outDate != null ? DateFormat('yyyy-MM-dd').format(outDate) : '',
            nights.toString(),
            b['status']?.toString() ?? '',
            b['source']?.toString() ?? '',
            (b['rate'] as num?)?.toDouble().toStringAsFixed(0) ?? '',
            '${b['adults'] ?? ''}',
          ]);
        }
        filename = 'gphms-bookings-$dateNow.csv';
        emptyMessage = 'No bookings to export';
      }

      if (rows.length <= 1) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(emptyMessage)),
          );
        }
        return;
      }

      final bytes = Uint8List.fromList(utf8.encode(_csvText(rows)));
      if (kIsWeb) {
        await Printing.sharePdf(bytes: bytes, filename: filename);
      } else {
        await shareFile(bytes, filename);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported ${rows.length - 1} row(s)')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _dateStr => DateFormat('yyyy-MM-dd').format(_date);

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider);
    final board = ref.watch(roomBoardProvider);
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    final dayStart = _dateStr;
    final monthStart = DateFormat('yyyy-MM-01').format(_date);
    final monthEnd = DateFormat('yyyy-MM-dd').format(DateTime(_date.year, _date.month + 1, 1));
    // timestamptz ranges (paid_at) need local-midnight bounds as UTC ISO
    // strings; bare 'yyyy-MM-dd' compares at DB-session (UTC) midnight and
    // shifts the window by hours. Date-column queries (bookingsOnDate,
    // bookingSources) correctly keep the bare dates above.
    final dayStartIso =
        DateTime(_date.year, _date.month, _date.day).toUtc().toIso8601String();
    final dayEndIso = DateTime(_date.year, _date.month, _date.day)
        .add(const Duration(days: 1))
        .toUtc()
        .toIso8601String();
    final monthStartIso =
        DateTime(_date.year, _date.month, 1).toUtc().toIso8601String();
    final monthEndIso =
        DateTime(_date.year, _date.month + 1, 1).toUtc().toIso8601String();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports'),
        actions: [
          IconButton(
            tooltip: 'Export CSV',
            onPressed: _busy ? null : () => _exportCsv(context),
            icon: const Icon(Icons.file_download_outlined),
          ),
          IconButton(
            tooltip: 'Open Day Book',
            onPressed: () => context.push('/dashboard/day-book?date=$_dateStr'),
            icon: const Icon(Icons.menu_book_rounded),
          ),
          IconButton(
            tooltip: 'Pick date',
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => setState(() {}),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() {}),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            _DateHeader(date: _date, onPick: _pickDate),
            const SizedBox(height: 8),

            // --- occupancy + room status -----------------------------------
            board.when(
              data: (rooms) {
                final occ = rooms.where((r) => r.room.status == 'occupied').length;
                final cleaning = rooms.where((r) => r.room.status == 'cleaning').length;
                final maint = rooms.where((r) => r.room.status == 'maintenance').length;
                final blocked = rooms.where((r) => r.room.status == 'blocked').length;
                final avail = rooms.where((r) => r.room.isAvailable).length;
                return _Section(
                  title: 'Occupancy',
                  child: Column(children: [
                    _StatRow(
                      label: 'Occupied',
                      value: '$occ of ${rooms.length} rooms',
                      icon: Icons.bed,
                      color: AppColors.danger,
                    ),
                    _StatRow(
                      label: 'Occupancy',
                      value: rooms.isEmpty
                          ? '0%'
                          : '${(occ / rooms.length * 100).toStringAsFixed(1)}%',
                      icon: Icons.pie_chart,
                      color: AppColors.info,
                    ),
                    _StatRow(
                      label: 'Available',
                      value: '$avail',
                      icon: Icons.check_circle_outline,
                      color: AppColors.success,
                    ),
                    _StatRow(
                      label: 'Cleaning / maintenance',
                      value: '$cleaning / $maint',
                      icon: Icons.cleaning_services,
                      color: AppColors.cleaning,
                    ),
                    if (blocked > 0)
                      _StatRow(
                        label: 'Blocked',
                        value: '$blocked',
                        icon: Icons.block,
                        color: Colors.black54,
                      ),
                  ]),
                );
              },
              loading: () => const SizedBox(height: 80, child: Center(child: CircularProgressIndicator())),
              error: (_, _) => const SizedBox.shrink(),
            ),

            // --- housekeeping board ----------------------------------------
            board.when(
              data: (rooms) {
                final todo = rooms
                    .where((r) => r.room.status == 'cleaning' || r.room.status == 'maintenance')
                    .toList()
                  ..sort((a, b) => a.room.floor.compareTo(b.room.floor));
                return _Section(
                  title: 'Housekeeping',
                  trailing: todo.isEmpty
                      ? 'All rooms ready'
                      : '${todo.length} room${todo.length == 1 ? '' : 's'} pending',
                  child: todo.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('No rooms are waiting for cleaning or maintenance.'),
                        )
                      : Column(children: [
                          for (final r in todo)
                            ListTile(
                              dense: true,
                              leading: Icon(
                                r.room.status == 'cleaning'
                                    ? Icons.cleaning_services
                                    : Icons.build,
                                color: r.room.status == 'cleaning' ? Colors.orange : Colors.grey,
                              ),
                              title: Text('Room ${r.room.number}'),
                              subtitle: Text('Floor ${r.room.floor} · ${r.category.name}'),
                              trailing: FilledButton.tonal(
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        setState(() => _busy = true);
                                        await ref
                                            .read(dbProvider)
                                            .setRoomStatus(r.room.id, 'available');
                                        if (mounted) setState(() => _busy = false);
                                      },
                                child: const Text('Ready'),
                              ),
                            ),
                        ]),
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
            ),

            // --- arrivals / departures -------------------------------------
            FutureBuilder<List<Map<String, dynamic>>>(
              future: db.bookingsOnDate(dayStart, arrivals: true),
              builder: (c, snap) {
                final list = snap.data ?? const [];
                return _Section(
                  title: 'Arrivals',
                  trailing: '${list.length} expected',
                  child: list.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('No arrivals on this date.'),
                        )
                      : Column(children: [
                          for (final b in list)
                            _BookingTile(
                              booking: b,
                              tone: AppColors.success,
                              onTap: () => _openFolioForBooking(b['id'] as String? ?? ''),
                            ),
                        ]),
                );
              },
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: db.bookingsOnDate(dayStart, arrivals: false),
              builder: (c, snap) {
                final list = snap.data ?? const [];
                return _Section(
                  title: 'Departures',
                  trailing: '${list.length} due',
                  child: list.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('No departures on this date.'),
                        )
                      : Column(children: [
                          for (final b in list)
                            _BookingTile(
                              booking: b,
                              tone: AppColors.cleaning,
                              onTap: () => _openFolioForBooking(b['id'] as String? ?? ''),
                            ),
                        ]),
                );
              },
            ),

            // --- in-house ---------------------------------------------------
            FutureBuilder<List<Map<String, dynamic>>>(
              future: db.inHouseBookings(),
              builder: (c, snap) {
                final list = snap.data ?? const [];
                return _Section(
                  title: 'In-house guests',
                  trailing: '${list.length} staying',
                  child: list.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('Nobody is checked in right now.'),
                        )
                      : Column(children: [
                          for (final b in list)
                            _BookingTile(booking: b, tone: AppColors.info),
                        ]),
                );
              },
            ),

            // --- revenue ----------------------------------------------------
            FutureBuilder<double>(
              future: db.revenueBetween(dayStartIso, dayEndIso),
              builder: (c, snap) => _Section(
                title: 'Revenue',
                trailing: DateFormat('d MMM').format(_date),
                child: Column(children: [
                  _StatRow(
                    label: "Day's collection",
                    value: inr.format(snap.data ?? 0),
                    icon: Icons.payments,
                    color: AppColors.success,
                  ),
                  FutureBuilder<double>(
                    future: db.revenueBetween(monthStartIso, monthEndIso),
                    builder: (c, m) => _StatRow(
                      label: 'Month to date',
                      value: inr.format(m.data ?? 0),
                      icon: Icons.calendar_month,
                      color: AppColors.info,
                    ),
                  ),
                  FutureBuilder<Map<String, double>>(
                    future: db.salesByMethod(dayStartIso, dayEndIso),
                    builder: (c, m) {
                      final map = m.data ?? const <String, double>{};
                      if (map.isEmpty) return const SizedBox.shrink();
                      return Column(children: [
                        const Divider(),
                        for (final e in map.entries)
                          _StatRow(
                            label: PaymentMethod.label(e.key),
                            value: inr.format(e.value),
                            icon: PaymentMethod.icon(e.key),
                            color: PaymentMethod.color(e.key),
                          ),
                      ]);
                    },
                  ),
                ]),
              ),
            ),

            // --- outstanding --------------------------------------------------
            FutureBuilder<List<OpenFolio>>(
              future: db.openFolios(),
              builder: (c, snap) {
                final folios = snap.data ?? const [];
                final outstanding = folios.fold<double>(0, (s, f) => s + f.balance);
                return _Section(
                  title: 'Outstanding (open folios)',
                  trailing: inr.format(outstanding),
                  child: folios.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('No open folios — nothing outstanding.'),
                        )
                      : Column(children: [
                          for (final f in folios.where((f) => f.balance > 0))
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.receipt_long),
                              title: Text('Room ${f.roomNumber} · ${f.guestName}'),
                              subtitle: Text(
                                  'Charged ${inr.format(f.charges)} · paid ${inr.format(f.payments)}'),
                              trailing: Text(inr.format(f.balance),
                                  style: TextStyle(
                                    color: f.balance > 0 ? Colors.red : Colors.green,
                                    fontWeight: FontWeight.bold,
                                  )),
                              onTap: () => context.push('/dashboard/folio/${f.id}'),
                            ),
                        ]),
                );
              },
            ),

            // --- booking sources ---------------------------------------------
            FutureBuilder<Map<String, int>>(
              future: db.bookingSources(monthStart, monthEnd),
              builder: (c, snap) {
                final map = snap.data ?? const <String, int>{};
                if (map.isEmpty) return const SizedBox.shrink();
                return _Section(
                  title: 'Booking sources (this month)',
                  child: Column(children: [
                    for (final e in map.entries)
                      _StatRow(
                        label: e.key,
                        value: '${e.value}',
                        icon: Icons.travel_explore,
                        color: AppColors.textMuted,
                      ),
                  ]),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Open the folio of a booking (arrivals/departures lists show bookings).
  Future<void> _openFolioForBooking(String bookingId) async {
    if (bookingId.isEmpty) return;
    final folio = await ref.read(dbProvider).folioForBooking(bookingId);
    if (folio != null && mounted) context.push('/dashboard/folio/${folio.id}');
  }

  Future<void> _pickDate() async {    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _date = picked);
  }
}

class _DateHeader extends StatelessWidget {
  final DateTime date;
  final VoidCallback onPick;
  const _DateHeader({required this.date, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final isToday = DateUtils.isSameDay(date, DateTime.now());
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppColors.goldSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.event_rounded,
                  color: AppColors.navy, size: 23),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isToday
                        ? 'Today'
                        : DateFormat('EEEE, d MMMM yyyy').format(date),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    DateFormat('d MMM yyyy').format(date),
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.tonal(
              onPressed: onPick,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                backgroundColor: AppColors.navy.withValues(alpha: 0.08),
                foregroundColor: AppColors.navy,
              ),
              child: const Text('Change'),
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
  final Widget child;
  const _Section({required this.title, this.trailing, required this.child});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 7),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                ),
                if (trailing != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.goldSoft,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      trailing!,
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            child,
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
    this.color = AppColors.navy,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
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
                fontWeight: FontWeight.w500,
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

class _BookingTile extends StatelessWidget {
  final Map<String, dynamic> booking;
  final Color tone;
  final VoidCallback? onTap;
  const _BookingTile({required this.booking, required this.tone, this.onTap});

  @override
  Widget build(BuildContext context) {
    final room = (booking['room'] as Map<String, dynamic>?) ?? const {};
    final guest = (booking['guest'] as Map<String, dynamic>?) ?? const {};
    final status = (booking['status'] ?? '').toString();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: tone.withValues(alpha: 0.12),
              child: Text(
                (room['number'] ?? '?').toString(),
                style: TextStyle(
                    color: tone, fontWeight: FontWeight.w800, fontSize: 11.5),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (guest['name'] ?? 'Guest').toString(),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Room ${(room['number'] ?? '—')} · ${(guest['phone'] ?? '')} · ${(booking['source'] ?? '')}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            StatusPill(
              label: status.replaceAll('-', ' '),
              color: tone,
            ),
          ],
        ),
      ),
    );
  }
}
