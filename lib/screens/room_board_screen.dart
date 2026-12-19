import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../widgets/room_card.dart';

/// Live room board — realtime across all signed-in devices.
class RoomBoardScreen extends ConsumerWidget {
  const RoomBoardScreen({super.key});

  Future<void> _onRoomTap(BuildContext context, WidgetRef ref, RoomWithCategory item) async {
    final db = ref.read(dbProvider);
    final pending = await db.activeBookingForRoom(item.room.id);
    if (!context.mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Room ${item.room.number} (${statusLabel(item.room.status)})'),
        children: [
          if (pending != null && pending['status'] == 'booked')
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'checkin'),
              child: const Text('Check in now'),
            ),
          if (item.room.isAvailable)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'book'),
              child: const Text('New booking'),
            ),
          if (item.room.status == 'occupied')
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'folio'),
              child: const Text('Open folio / check-out'),
            ),
          // Never offer housekeeping/maintenance for an occupied room:
          // flipping its status mid-stay would free it for double-booking.
          if (item.room.status != 'occupied') ...[
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'cleaning'),
              child: const Text('Mark for cleaning'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'maintenance'),
              child: const Text('Mark maintenance'),
            ),
          ],
          if (item.room.status == 'cleaning' || item.room.status == 'maintenance')
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'available'),
              child: const Text('Mark available'),
            ),
        ],
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'checkin':
        try {
          await db.checkInBooking(pending!['id'] as String);
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Check-in failed: $e')),
            );
          }
        }
      case 'book':
        context.push('/bookings/new?roomId=${item.room.id}');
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
                        'No checked-in guest for room ${item.room.number}')),
              );
            }
            return;
          }
          final bookingId = rows.first['id'] as String;
          // Legacy bookings (no folio yet) get one instead of a silent no-op.
          var folio = await db.folioForBooking(bookingId);
          folio ??= await db.openFolio(bookingId);
          if (context.mounted) {
            context.push('/folio/${folio.id}');
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not open folio: $e')),
            );
          }
        }
      default:
        const allowed = {'available', 'cleaning', 'maintenance', 'blocked'};
        if (!allowed.contains(action) || item.room.status == 'occupied') {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                  content: Text('Cannot change the status of an occupied room')),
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(roomBoardProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Room board'),
        actions: [
          IconButton(onPressed: () => context.push('/bookings/new'), icon: const Icon(Icons.add)),
          IconButton(onPressed: () => context.go('/dashboard'), icon: const Icon(Icons.dashboard)),
        ],
      ),
      body: board.when(
        data: (rooms) {
          final byFloor = <int, List<RoomWithCategory>>{};
          for (final r in rooms) {
            (byFloor[r.room.floor] ??= []).add(r);
          }
          final floors = byFloor.keys.toList()..sort();
          final occupied = rooms.where((r) => r.room.status == 'occupied').length;
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(roomBoardProvider),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${rooms.length} rooms · $occupied occupied',
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final s in const ['available', 'occupied', 'cleaning', 'maintenance'])
                              _LegendChip(s),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                for (final f in floors) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                      child: Text('Floor $f',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    sliver: SliverGrid(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 130,
                        childAspectRatio: 0.85,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (c, i) => RoomCard(
                          item: byFloor[f]![i],
                          onTap: () => _onRoomTap(context, ref, byFloor[f]![i]),
                        ),
                        childCount: byFloor[f]!.length,
                      ),
                    ),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(statusLabel(status), style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}
