import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// Active reservations and in-house stays. Upcoming ('booked') rows can be
/// checked in or cancelled here; checked-in rows open their folio; recently
/// checked-out stays can be reopened to undo a mistaken check-out.
class BookingsScreen extends ConsumerWidget {
  const BookingsScreen({super.key});

  static Map<String, dynamic> _map(Object? value) => value is Map
      ? Map<String, dynamic>.from(value)
      : const <String, dynamic>{};

  static DateTime? _date(Object? value) =>
      DateTime.tryParse((value ?? '').toString());

  static String _fmtDate(DateTime? date) =>
      date == null ? '—' : DateFormat('d MMM yyyy').format(date);

  void _invalidate(WidgetRef ref) {
    ref.invalidate(activeBookingsProvider);
    ref.invalidate(activeBookingDetailsProvider);
    ref.invalidate(recentCheckoutsProvider);
    ref.invalidate(roomsProvider);
    ref.invalidate(inHouseCountProvider);
  }

  Future<void> _refresh(WidgetRef ref) async {
    _invalidate(ref);
    try {
      await Future.wait([
        ref.read(activeBookingDetailsProvider.future),
        ref.read(recentCheckoutsProvider.future),
      ]);
    } catch (_) {
      // The error state is rendered by the provider watchers.
    }
  }

  Future<void> _checkIn(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking,
  ) async {
    final guest = _map(booking['guest']);
    final room = _map(booking['room']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Check in guest?'),
        content: Text(
          'Check in ${guest['name'] ?? 'this guest'} to Room '
          '${room['number'] ?? '—'}? A folio will be opened.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Check in'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(dbProvider).checkInBooking(booking['id'] as String);
      _invalidate(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Checked in — Room ${room['number'] ?? '—'} folio opened',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Check-in failed: $e')));
    }
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking,
  ) async {
    final guest = _map(booking['guest']);
    final room = _map(booking['room']);
    final checkIn = _date(booking['check_in']);
    final checkOut = _date(booking['check_out']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cancel booking?'),
        content: Text(
          'Cancel ${guest['name'] ?? 'this booking'} for Room '
          '${room['number'] ?? '—'} '
          '(${_fmtDate(checkIn)} → ${_fmtDate(checkOut)})? '
          'The room will be free for those dates again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep booking'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Cancel booking'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref
          .read(dbProvider)
          .setBookingStatus(booking['id'] as String, 'cancelled');
      _invalidate(ref);
      ref.invalidate(guestCountProvider);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Booking cancelled')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not cancel booking: $e')));
    }
  }

  Future<void> _openFolio(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking,
  ) async {
    try {
      final db = ref.read(dbProvider);
      final bookingId = booking['id'] as String;
      var folio = await db.folioForBooking(bookingId);
      folio ??= await db.openFolio(bookingId);
      if (!context.mounted) return;
      context.push('/dashboard/folio/${folio.id}');
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not open folio: $e')));
    }
  }

  Future<void> _reopen(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> booking,
  ) async {
    final guest = _map(booking['guest']);
    final room = _map(booking['room']);
    final checkIn = _date(booking['check_in']);
    final checkOut = _date(booking['check_out']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reopen check-out?'),
        content: Text(
          'Reopen ${guest['name'] ?? 'this guest'} in Room '
          '${room['number'] ?? '—'} '
          '(${_fmtDate(checkIn)} → ${_fmtDate(checkOut)})?\n\n'
          'Use this only if check-out was done by mistake. The booking goes '
          'back to checked-in, the room is marked occupied and the folio '
          'opens for editing again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep checked out'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Reopen stay'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final folioId = await ref
          .read(dbProvider)
          .reopenBooking(booking['id'] as String);
      _invalidate(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Stay reopened — Room ${room['number'] ?? '—'} occupied again',
          ),
        ),
      );
      context.push('/dashboard/folio/$folioId');
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not reopen stay: $e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings = ref.watch(activeBookingDetailsProvider);
    final recent = ref.watch(recentCheckoutsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bookings'),
        actions: [
          IconButton(
            tooltip: 'New booking',
            onPressed: () => context.push('/dashboard/bookings/new'),
            icon: const Icon(Icons.add_rounded),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => _invalidate(ref),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: bookings.when(
        data: (list) {
          final reserved =
              list
                  .where((b) => (b['status'] ?? '').toString() == 'booked')
                  .toList()
                ..sort(
                  (a, b) => (a['check_in'] ?? '').toString().compareTo(
                    (b['check_in'] ?? '').toString(),
                  ),
                );
          final inHouse = list
              .where((b) => (b['status'] ?? '').toString() == 'checked-in')
              .toList();

          return RefreshIndicator(
            onRefresh: () => _refresh(ref),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _CountCard(
                        label: 'Upcoming',
                        value: '${reserved.length}',
                        color: AppColors.warning,
                        icon: Icons.event_available_rounded,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _CountCard(
                        label: 'In-house',
                        value: '${inHouse.length}',
                        color: AppColors.info,
                        icon: Icons.hotel_class_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (list.isEmpty)
                  SizedBox(
                    height: 300,
                    child: AppEmptyState(
                      icon: Icons.event_note_rounded,
                      title: 'No active bookings',
                      message:
                          'Upcoming reservations and checked-in guests will '
                          'appear here.',
                      action: FilledButton.icon(
                        onPressed: () =>
                            context.push('/dashboard/bookings/new'),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('New booking'),
                      ),
                    ),
                  )
                else ...[
                  if (reserved.isNotEmpty) ...[
                    _SectionTitle(
                      title: 'Upcoming reservations',
                      count: reserved.length,
                      color: AppColors.warning,
                    ),
                    const SizedBox(height: 10),
                    for (final booking in reserved)
                      _BookingCard(
                        booking: booking,
                        onCheckIn: () => _checkIn(context, ref, booking),
                        onCancel: () => _cancel(context, ref, booking),
                      ),
                  ],
                  if (inHouse.isNotEmpty) ...[
                    if (reserved.isNotEmpty) const SizedBox(height: 18),
                    _SectionTitle(
                      title: 'In-house guests',
                      count: inHouse.length,
                      color: AppColors.info,
                    ),
                    const SizedBox(height: 10),
                    for (final booking in inHouse)
                      _BookingCard(
                        booking: booking,
                        onOpenFolio: () => _openFolio(context, ref, booking),
                      ),
                  ],
                ],
                recent.when(
                  data: (checkouts) {
                    if (checkouts.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 18),
                        _SectionTitle(
                          title: 'Recently checked out',
                          count: checkouts.length,
                          color: AppColors.navy,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Mistaken check-out? Reopen a stay to mark the room '
                          'occupied and edit its folio again.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final booking in checkouts)
                          _BookingCard(
                            booking: booking,
                            onReopen: () => _reopen(context, ref, booking),
                          ),
                      ],
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (e, _) => Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Text(
                      'Could not load recent check-outs: $e',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
        loading: () => const AppLoading(label: 'Loading bookings…'),
        error: (e, _) =>
            AppErrorState(message: '$e', onRetry: () => _invalidate(ref)),
      ),
    );
  }
}

class _CountCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData icon;

  const _CountCard({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final int count;
  final Color color;

  const _SectionTitle({
    required this.title,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _BookingCard extends StatelessWidget {
  final Map<String, dynamic> booking;
  final VoidCallback? onCheckIn;
  final VoidCallback? onCancel;
  final VoidCallback? onOpenFolio;
  final VoidCallback? onReopen;

  const _BookingCard({
    required this.booking,
    this.onCheckIn,
    this.onCancel,
    this.onOpenFolio,
    this.onReopen,
  });

  Map<String, dynamic> get _guest => booking['guest'] is Map
      ? Map<String, dynamic>.from(booking['guest'])
      : {};

  Map<String, dynamic> get _room =>
      booking['room'] is Map ? Map<String, dynamic>.from(booking['room']) : {};

  DateTime? _parse(Object? v) => DateTime.tryParse((v ?? '').toString());

  String _fmt(DateTime? d) =>
      d == null ? '—' : DateFormat('d MMM yyyy').format(d);

  int get _nights {
    final from = _parse(booking['check_in']);
    final to = _parse(booking['check_out']);
    if (from == null || to == null) return 0;
    return DateTime.utc(
      to.year,
      to.month,
      to.day,
    ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
  }

  @override
  Widget build(BuildContext context) {
    final guest = _guest;
    final room = _room;
    final status = (booking['status'] ?? '').toString();
    final isBooked = status == 'booked';
    final isCheckedOut = status == 'checked-out';
    final tone = isBooked
        ? AppColors.warning
        : (isCheckedOut ? const Color(0xFF64748B) : AppColors.info);
    final checkIn = _parse(booking['check_in']);
    final checkOut = _parse(booking['check_out']);
    final adults = booking['adults'] ?? 0;
    final children = booking['children'] ?? 0;
    final source = (booking['source'] ?? '').toString();
    final rate = (booking['rate'] as num?)?.toDouble() ?? 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: tone.withValues(alpha: 0.14),
                child: Text(
                  (room['number'] ?? '?').toString(),
                  style: TextStyle(
                    color: tone,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (guest['name'] ?? 'Guest').toString(),
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Room ${room['number'] ?? '—'} · '
                      '${guest['phone'] ?? 'no phone'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(label: status.replaceAll('-', ' '), color: tone),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.date_range_rounded, size: 15, color: tone),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${_fmt(checkIn)} → ${_fmt(checkOut)}'
                  '${_nights > 0 ? ' · $_nights night${_nights == 1 ? '' : 's'}' : ''}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$source · $adults adult${adults == 1 ? '' : 's'}'
            '${(children as num) > 0 ? ' · $children child${children == 1 ? '' : 'ren'}' : ''}'
            ' · ₹${rate.toStringAsFixed(0)}/night',
            style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
          ),
          if (isCheckedOut && booking['closed_at'] != null) ...[
            const SizedBox(height: 4),
            Text(
              'Checked out ${DateFormat('d MMM yyyy, h:mm a').format(_parse(booking['closed_at'])!.toLocal())}',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textMuted,
              ),
            ),
          ],
          if (isBooked) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onCheckIn,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.success,
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(Icons.login_rounded, size: 17),
                  label: const Text('Check in'),
                ),
                OutlinedButton.icon(
                  onPressed: onCancel,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: BorderSide(
                      color: AppColors.danger.withValues(alpha: 0.4),
                    ),
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 17),
                  label: const Text('Cancel booking'),
                ),
              ],
            ),
          ] else if (onOpenFolio != null) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onOpenFolio,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              icon: const Icon(Icons.receipt_long_rounded, size: 17),
              label: const Text('Open folio'),
            ),
          ] else if (onReopen != null) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onReopen,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.navy,
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              icon: const Icon(Icons.undo_rounded, size: 17),
              label: const Text('Reopen stay'),
            ),
          ],
        ],
      ),
    );
  }
}
