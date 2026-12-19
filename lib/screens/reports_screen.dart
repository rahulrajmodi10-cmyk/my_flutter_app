import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../services/db_service.dart';

/// Daily reports: arrivals/departures, housekeeping, revenue and outstanding.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  DateTime _date = DateTime.now();
  bool _busy = false;

  String get _dateStr => DateFormat('yyyy-MM-dd').format(_date);

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider);
    final board = ref.watch(roomBoardProvider);
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    final dayStart = _dateStr;
    final dayEnd = DateFormat('yyyy-MM-dd').format(_date.add(const Duration(days: 1)));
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
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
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
                      color: Colors.red,
                    ),
                    _StatRow(
                      label: 'Occupancy',
                      value: rooms.isEmpty
                          ? '0%'
                          : '${(occ / rooms.length * 100).toStringAsFixed(1)}%',
                      icon: Icons.pie_chart,
                      color: Colors.indigo,
                    ),
                    _StatRow(
                      label: 'Available',
                      value: '$avail',
                      icon: Icons.check_circle_outline,
                      color: Colors.green,
                    ),
                    _StatRow(
                      label: 'Cleaning / maintenance',
                      value: '$cleaning / $maint',
                      icon: Icons.cleaning_services,
                      color: Colors.orange,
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
                              tone: Colors.green,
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
                              tone: Colors.orange,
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
                            _BookingTile(booking: b, tone: Colors.indigo),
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
                    color: Colors.green,
                  ),
                  FutureBuilder<double>(
                    future: db.revenueBetween(monthStartIso, monthEndIso),
                    builder: (c, m) => _StatRow(
                      label: 'Month to date',
                      value: inr.format(m.data ?? 0),
                      icon: Icons.calendar_month,
                      color: Colors.indigo,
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
                            label: e.key.toUpperCase(),
                            value: inr.format(e.value),
                            icon: Icons.credit_card,
                            color: Colors.blueGrey,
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
                              onTap: () => context.push('/folio/${f.id}'),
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
                        color: Colors.blueGrey,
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
    if (folio != null && mounted) context.push('/folio/${folio.id}');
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
      child: ListTile(
        leading: const Icon(Icons.event),
        title: Text(isToday ? 'Today' : DateFormat('EEEE, d MMMM yyyy').format(date)),
        subtitle: Text(DateFormat('d MMM yyyy').format(date)),
        trailing: TextButton(onPressed: onPick, child: const Text('Change')),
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
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(title,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            if (trailing != null)
              Text(trailing!,
                  style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 4),
          child,
        ]),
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
    this.color = Colors.indigo,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(label),
      trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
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
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: tone.withValues(alpha: 0.15),
        child: Text((room['number'] ?? '?').toString(),
            style: TextStyle(color: tone, fontWeight: FontWeight.bold, fontSize: 12)),
      ),
      title: Text((guest['name'] ?? 'Guest').toString()),
      subtitle: Text(
          '${(room['number'] ?? '—')} · ${(guest['phone'] ?? '')} · ${(booking['source'] ?? '')}'),
      trailing: Text(status.replaceAll('-', ' '),
          style: TextStyle(color: tone, fontWeight: FontWeight.w600, fontSize: 12)),
      onTap: onTap,
    );
  }
}
