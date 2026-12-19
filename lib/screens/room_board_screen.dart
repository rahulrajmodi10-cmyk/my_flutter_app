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
    final action = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Room ${item.room.number} (${item.room.status})'),
        children: [
          if (item.room.isAvailable)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'book'),
              child: const Text('New booking / check-in'),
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
    final db = ref.read(dbProvider);
    void snack(String msg) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    }

    switch (action) {
      case 'book':
        context.push('/bookings/new?roomId=${item.room.id}');
      case 'folio':
        try {
          // The stay in-house NOW: the checked-in booking for this room,
          // earliest check-in first. (The old query took any booked/
          // checked-in row with no order — it could open a future
          // booking's folio.)
          final rows = await db.client
              .from('booking')
              .select('id')
              .eq('room_id', item.room.id)
              .eq('status', 'checked-in')
              .order('check_in')
              .limit(1);
          if (rows.isEmpty) {
            snack('No checked-in guest for room ${item.room.number}');
            return;
          }
          final bookingId = rows.first['id'] as String;
          // Legacy bookings (created before check-in opened a folio) get
          // one now instead of silently doing nothing.
          var folio = await db.folioForBooking(bookingId);
          folio ??= await db.openFolio(bookingId);
          if (context.mounted) {
            context.push('/folio/${folio.id}');
          }
        } catch (e) {
          snack('Could not open folio: $e');
        }
      default:
        // Only real room statuses may be applied; never blindly trust the
        // dialog result with an occupied room.
        const allowed = {'available', 'cleaning', 'maintenance', 'blocked'};
        if (!allowed.contains(action) || item.room.status == 'occupied') {
          snack('Cannot change the status of an occupied room');
          return;
        }
        try {
          await db.setRoomStatus(item.room.id, action);
        } catch (e) {
          snack('Could not update room status: $e');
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
        data: (rooms) => GridView.builder(
          padding: const EdgeInsets.all(8),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 140,
            childAspectRatio: 0.9,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: rooms.length,
          itemBuilder: (c, i) => RoomCard(
            item: rooms[i],
            onTap: () => _onRoomTap(context, ref, rooms[i]),
          ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }
}
