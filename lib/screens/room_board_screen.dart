import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../providers/time_format_provider.dart';
import '../theme/app_theme.dart';
import '../utils/payment_method.dart';
import '../widgets/check_in_dialog.dart';
import '../widgets/room_card.dart';
import '../widgets/ui_kit.dart';

/// Live room board — realtime across all signed-in devices.
class RoomBoardScreen extends ConsumerStatefulWidget {
  const RoomBoardScreen({super.key});

  @override
  ConsumerState<RoomBoardScreen> createState() => _RoomBoardState();

  static Future<void> _onRoomTap(
    BuildContext context,
    WidgetRef ref,
    RoomWithCategory item,
  ) async {
    final db = ref.read(dbProvider);
    final pending = await db.activeBookingForRoom(item.room.id);
    Map<String, dynamic>? lastCheckout;
    if (item.room.status == 'cleaning') {
      try {
        final recent = await db.recentCheckouts(limit: 30);
        for (final b in recent) {
          if (b['room_id'] == item.room.id) {
            lastCheckout = b;
            break;
          }
        }
      } catch (_) {
        // The room sheet must still work if history cannot be fetched.
      }
    }
    if (!context.mounted) return;
    final lastGuest = lastCheckout?['guest'];
    final lastCheckoutGuestName = lastGuest is Map
        ? (lastGuest['name'] ?? 'Guest')
        : 'Guest';
    final isReserved =
        item.room.status == 'available' &&
        pending != null &&
        pending['status'] == 'booked';
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Room ${item.room.number}',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                            ),
                          ),
                          Text(
                            '${item.category.name} · Floor ${item.room.floor} · ₹${item.price.toStringAsFixed(0)}/night',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    StatusPill(
                      label: isReserved
                          ? 'Reserved'
                          : statusLabel(item.room.status),
                      color: isReserved
                          ? statusColor('reserved')
                          : statusColor(item.room.status),
                      icon: isReserved
                          ? statusIcon('reserved')
                          : statusIcon(item.room.status),
                    ),
                  ],
                ),
              ),
              const Divider(height: 8),
              if (pending != null && pending['status'] == 'booked')
                ListTile(
                  leading: const Icon(
                    Icons.login_rounded,
                    color: AppColors.success,
                  ),
                  title: const Text('Check in now'),
                  subtitle: Text(
                    '${pending['check_in']} → ${pending['check_out']} · opens folio',
                  ),
                  onTap: () => Navigator.pop(c, 'checkin'),
                ),
              if (item.room.isAvailable)
                ListTile(
                  leading: const Icon(
                    Icons.add_box_outlined,
                    color: AppColors.navy,
                  ),
                  title: const Text('New booking'),
                  onTap: () => Navigator.pop(c, 'book'),
                ),
              if (item.room.status == 'occupied')
                ListTile(
                  leading: const Icon(
                    Icons.receipt_long_outlined,
                    color: AppColors.navy,
                  ),
                  title: const Text('Open folio / check-out'),
                  onTap: () => Navigator.pop(c, 'folio'),
                ),
              if (item.room.status == 'occupied' && pending != null)
                ListTile(
                  leading: const Icon(Icons.swap_horiz_rounded, color: AppColors.info),
                  title: const Text('Shift room'),
                  subtitle: const Text('Move guest to another room (records reason)'),
                  onTap: () => Navigator.pop(c, 'shift'),
                ),
              if (lastCheckout != null)
                ListTile(
                  leading: const Icon(
                    Icons.undo_rounded,
                    color: AppColors.warning,
                  ),
                  title: const Text('Reopen last check-out'),
                  subtitle: Text(
                    '$lastCheckoutGuestName · ${lastCheckout['check_in']} → '
                    '${lastCheckout['check_out']} · edit folio',
                  ),
                  onTap: () => Navigator.pop(c, 'reopen'),
                ),
              // Never offer housekeeping/maintenance for an occupied room:
              // flipping its status mid-stay would free it for double-booking.
              if (item.room.status == 'blocked')
                ListTile(
                  leading: const Icon(
                    Icons.check_circle_outline_rounded,
                    color: AppColors.success,
                  ),
                  title: const Text('Unblock room'),
                  subtitle: Text(
                    item.room.blockedReason == null
                        ? 'Take this room back in service'
                        : 'Reason on file: ${item.room.blockedReason}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onTap: () => Navigator.pop(c, 'unblock'),
                )
              else if (item.room.status != 'occupied') ...[
                ListTile(
                  leading: const Icon(
                    Icons.cleaning_services_outlined,
                    color: AppColors.cleaning,
                  ),
                  title: const Text('Mark for cleaning'),
                  onTap: () => Navigator.pop(c, 'cleaning'),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.build_outlined,
                    color: Color(0xFF6B7280),
                  ),
                  title: const Text('Mark maintenance'),
                  onTap: () => Navigator.pop(c, 'maintenance'),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.block_rounded,
                    color: AppColors.danger,
                  ),
                  title: const Text('Block room'),
                  subtitle: const Text(
                    'Out of service (e.g. heavy issue)',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  onTap: () => Navigator.pop(c, 'block'),
                ),
              ],
              if (item.room.status == 'cleaning' ||
                  item.room.status == 'maintenance')
                ListTile(
                  leading: const Icon(
                    Icons.check_circle_outline_rounded,
                    color: AppColors.success,
                  ),
                  title: const Text('Mark available'),
                  onTap: () => Navigator.pop(c, 'available'),
                ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'checkin':
        final booking = pending!;
        final advance = (booking['advance'] as num?)?.toDouble() ?? 0;
        final guest = booking['guest'];
        final guestName = guest is Map ? guest['name'] as String? : null;
        final use24 = ref.read(timeFormatProvider).asData?.value ?? false;
        final details = await showCheckInDialog(
          context,
          use24: use24,
          guestName: guestName,
          roomNumber: item.room.number,
          initialAmount: advance,
        );
        if (details == null || !context.mounted) return;
        try {
          await db.checkInBooking(
            booking['id'] as String,
            actualCheckInAt: details.actualCheckInAt,
            amountAtCheckIn: details.amount,
            paymentMethod: details.method,
          );
          if (context.mounted) {
            final methodLabel =
                details.amount > 0 ? ' · ${PaymentMethod.label(details.method)}' : '';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Checked in — Room ${item.room.number} folio opened$methodLabel',
                ),
              ),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('Check-in failed: $e')));
          }
        }
      case 'book':
        context.push('/dashboard/bookings/new?roomId=${item.room.id}');
      case 'reopen':
        final last = lastCheckout!;
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Reopen last check-out?'),
            content: Text(
              'Reopen $lastCheckoutGuestName in Room ${item.room.number} '
              '(${last['check_in']} → ${last['check_out']})?\n\n'
              'The booking goes back to checked-in, the room is marked '
              'occupied and the folio opens for editing again.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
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
          final folioId = await db.reopenBooking(last['id'] as String);
          ref.invalidate(activeBookingsProvider);
          ref.invalidate(activeBookingDetailsProvider);
          ref.invalidate(recentCheckoutsProvider);
          ref.invalidate(roomsProvider);
          ref.invalidate(inHouseCountProvider);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Room ${item.room.number} reopened — folio editable again',
              ),
            ),
          );
          context.push('/dashboard/folio/$folioId');
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not reopen stay: $e')),
            );
          }
        }
      case 'folio':
        try {
          // The stay in-house NOW (checked-in, earliest first) — never an
          // arbitrary future booking.
          final rows = await db.client
              .from('booking')
              .select('id')
              .eq('room_id', item.room.id)
              .eq('status', 'checked-in')
              .order('check_in')
              .limit(1);
          if (rows.isEmpty) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'No checked-in guest for room ${item.room.number}',
                  ),
                ),
              );
            }
            return;
          }
          final bookingId = rows.first['id'] as String;
          // Legacy bookings (no folio yet) get one instead of a silent no-op.
          var folio = await db.folioForBooking(bookingId);
          folio ??= await db.openFolio(bookingId);
          if (context.mounted) {
            context.push('/dashboard/folio/${folio.id}');
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('Could not open folio: $e')));
          }
        }
      case 'shift':
        final allRooms = await db.rooms();
        final candidates = allRooms.where((r) => r.id != item.room.id && r.status != 'occupied' && r.status != 'maintenance').toList();
        if (!context.mounted) return;
        if (candidates.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No available room to shift to')));
          return;
        }
        String? toRoomId = candidates.first.id;
        String oldRoomStatus = 'available';
        final reason = TextEditingController();
        final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, setD) => AlertDialog(
          title: const Text('Shift room'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: toRoomId,
              decoration: const InputDecoration(labelText: 'Move to room'),
              items: [for (final r in candidates) DropdownMenuItem(value: r.id, child: Text('Room ${r.number} (${r.status})'))],
              onChanged: (v) => setD(() => toRoomId = v),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: oldRoomStatus,
              decoration: const InputDecoration(labelText: 'Mark old room as'),
              items: const [
                DropdownMenuItem(value: 'available', child: Text('Available')),
                DropdownMenuItem(value: 'cleaning', child: Text('Needs cleaning')),
                DropdownMenuItem(value: 'maintenance', child: Text('Maintenance')),
                DropdownMenuItem(value: 'blocked', child: Text('Blocked / issue')),
              ],
              onChanged: (v) => setD(() => oldRoomStatus = v ?? 'available'),
            ),
            const SizedBox(height: 10),
            TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason (e.g. AC issue)'), maxLines: 2),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Shift')),
          ],
        )));
        final reasonText = reason.text.trim();
        reason.dispose();
        if (ok != true || toRoomId == null) return;
        try {
          await db.shiftBookingRoom(pending!['id'] as String, toRoomId: toRoomId!, reason: reasonText, markOldRoom: oldRoomStatus);
          ref.invalidate(activeBookingsProvider);
          ref.invalidate(activeBookingDetailsProvider);
          ref.invalidate(roomsProvider);
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Room shifted and recorded')));
        } catch (e) {
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not shift room: $e')));
        }
      case 'block':
        final reason = TextEditingController();
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => StatefulBuilder(builder: (c, setD) => AlertDialog(
            title: const Text('Block room'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Block room ${item.room.number}? It will show as blocked on the board and cannot be booked.'),
              const SizedBox(height: 10),
              TextField(
                controller: reason,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason (e.g. AC issue)',
                ),
              ),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Block')),
            ],
          )),
        );
        final reasonText = reason.text.trim();
        reason.dispose();
        if (ok != true) return;
        try {
          await db.setRoomBlocked(item.room.id, blocked: true, reason: reasonText);
          ref.invalidate(roomsProvider);
          ref.invalidate(roomBoardProvider);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Room ${item.room.number} blocked')),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not block room: $e')),
            );
          }
        }
      case 'unblock':
        try {
          await db.setRoomBlocked(item.room.id, blocked: false);
          ref.invalidate(roomsProvider);
          ref.invalidate(roomBoardProvider);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Room ${item.room.number} unblocked')),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not unblock room: $e')),
            );
          }
        }
      default:
        const allowed = {'available', 'cleaning', 'maintenance'};
        if (!allowed.contains(action) || item.room.status == 'occupied') {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Cannot change the status of an occupied room'),
              ),
            );
          }
          return;
        }
        try {
          await db.setRoomStatus(item.room.id, action);
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not update room status: $e')),
            );
          }
        }
    }
  }

}

class _RoomBoardState extends ConsumerState<RoomBoardScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String _statusFilter = 'all';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final board = ref.watch(roomBoardProvider);
    final activeBookings =
        ref.watch(activeBookingsProvider).asData?.value ?? const [];
    final reservedRoomIds = <String>{
      for (final b in activeBookings)
        if (b.status == 'booked') b.roomId,
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Room board'),
        actions: [
          IconButton(
            tooltip: 'Bookings',
            onPressed: () => context.push('/dashboard/bookings'),
            icon: const Icon(Icons.event_note_rounded),
          ),
          IconButton(
            tooltip: 'New booking',
            onPressed: () => context.push('/dashboard/bookings/new'),
            icon: const Icon(Icons.add_rounded),
          ),
          IconButton(
            tooltip: 'Dashboard',
            onPressed: () => context.go('/dashboard'),
            icon: const Icon(Icons.dashboard_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: board.when(
        data: (rooms) {
          final query = _query.trim().toLowerCase();
          final filtered = rooms.where((r) {
            final isReserved = r.room.status == 'available' &&
                reservedRoomIds.contains(r.room.id);
            final effectiveStatus = isReserved ? 'reserved' : r.room.status;
            final matchesStatus = _statusFilter == 'all' ||
                effectiveStatus == _statusFilter;
            final matchesQuery = query.isEmpty ||
                r.room.number.toLowerCase().contains(query) ||
                r.category.name.toLowerCase().contains(query);
            return matchesStatus && matchesQuery;
          }).toList();
          final byFloor = <int, List<RoomWithCategory>>{};
          for (final r in filtered) {
            (byFloor[r.room.floor] ??= []).add(r);
          }
          final floors = byFloor.keys.toList()..sort();
          final occupied = rooms
              .where((r) => r.room.status == 'occupied')
              .length;
          final available = rooms
              .where((r) => r.room.status == 'available')
              .length;
          final cleaning = rooms
              .where((r) => r.room.status == 'cleaning')
              .length;
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(roomBoardProvider),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSearchField(
                          controller: _searchController,
                          hint: 'Search room or category…',
                          onChanged: (v) => setState(() => _query = v),
                        ),
                        const SizedBox(height: 10),
                        AppFilterChips(
                          options: const [
                            'all',
                            'available',
                            'occupied',
                            'reserved',
                            'cleaning',
                            'maintenance',
                            'blocked',
                          ],
                          selected: _statusFilter,
                          onSelected: (v) => setState(() => _statusFilter = v),
                          label: (v) => v == 'all' ? 'All' : statusLabel(v),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [AppColors.navy, AppColors.navyLight],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              _BoardStat(
                                label: 'Total',
                                value: '${rooms.length}',
                                color: Colors.white,
                              ),
                              _BoardStat(
                                label: 'Occupied',
                                value: '$occupied',
                                color: const Color(0xFFFF8A80),
                              ),
                              _BoardStat(
                                label: 'Available',
                                value: '$available',
                                color: const Color(0xFF81C784),
                              ),
                              _BoardStat(
                                label: 'Cleaning',
                                value: '$cleaning',
                                color: const Color(0xFFFFCC80),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final s in const [
                              'available',
                              'reserved',
                              'occupied',
                              'cleaning',
                              'maintenance',
                            ])
                              _LegendChip(s),
                          ],
                        ),
                        if (reservedRoomIds.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            '${reservedRoomIds.length} room${reservedRoomIds.length == 1 ? '' : 's'} reserved for upcoming dates — tap Bookings to view',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textMuted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                for (final f in floors) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                      child: Row(
                        children: [
                          Text(
                            'Floor $f',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${byFloor[f]!.length} rooms',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 144,
                            childAspectRatio: 0.86,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                      delegate: SliverChildBuilderDelegate(
                        (c, i) => RoomCard(
                          item: byFloor[f]![i],
                          reserved: reservedRoomIds.contains(
                            byFloor[f]![i].room.id,
                          ),
                          onTap: () => RoomBoardScreen._onRoomTap(
                            context,
                            ref,
                            byFloor[f]![i],
                          ),
                        ),
                        childCount: byFloor[f]!.length,
                      ),
                    ),
                  ),
                ],
                if (filtered.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 40, 16, 32),
                      child: AppEmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No rooms match',
                        message:
                            'Try a different room number or category, or clear the status filter.',
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            ),
          );
        },
        loading: () => const AppLoading(label: 'Loading room board…'),
        error: (e, _) => AppErrorState(
          message: '$e',
          onRetry: () => ref.invalidate(roomBoardProvider),
        ),
      ),
    );
  }
}

class _BoardStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _BoardStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  final String status;
  const _LegendChip(this.status);

  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            statusLabel(status),
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}
