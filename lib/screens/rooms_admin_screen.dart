import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../widgets/room_card.dart';

/// Admin: manage rooms and categories (admin role enforced by RLS too).
class RoomsAdminScreen extends ConsumerWidget {
  const RoomsAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(roomBoardProvider);
    final cats = ref.watch(categoriesProvider);
    final staff = ref.watch(staffProvider);
    final isAdmin = staff.asData?.value?.isAdmin ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rooms & categories'),
        actions: [
          IconButton(
            tooltip: 'Add room',
            onPressed: isAdmin ? () => _addRoom(context, ref) : null,
            icon: const Icon(Icons.add_home),
          ),
          IconButton(
            tooltip: 'Add category',
            onPressed: isAdmin ? () => _addCategory(context, ref) : null,
            icon: const Icon(Icons.category),
          ),
        ],
      ),
      body: Column(
        children: [
          cats.when(
            data: (list) => Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(
                spacing: 8,
                children: list
                    .map((c) => Chip(
                          label: Text('${c.name} — ₹${c.basePrice.toStringAsFixed(0)} +${c.gstRate}% GST (${c.sacCode})'),
                        ))
                    .toList(),
              ),
            ),
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => const SizedBox.shrink(),
          ),
          const Divider(height: 1),
          Expanded(
            child: board.when(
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
                  onTap: () => _roomMenu(context, ref, rooms[i]),
                ),
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _roomMenu(BuildContext context, WidgetRef ref, RoomWithCategory item) async {
    final db = ref.read(dbProvider);
    final staff = ref.read(staffProvider).asData?.value;
    final isAdmin = staff?.isAdmin ?? false;
    final action = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Room ${item.room.number}'),
        children: [
          for (final s in ['available', 'cleaning', 'maintenance', 'blocked'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, s),
              child: Text('Set $s${item.room.status == s ? ' (current)' : ''}'),
            ),
        ],
      ),
    );
    if (action == null || !isAdmin) return;
    await db.setRoomStatus(item.room.id, action);
  }

  Future<void> _addRoom(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final cats = await ref.read(categoriesProvider.future);
    if (!context.mounted || cats.isEmpty) return;
    final number = TextEditingController();
    final floor = TextEditingController(text: '1');
    String? catId = cats.isNotEmpty ? cats.first.id : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Add room'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: number,
              decoration: const InputDecoration(labelText: 'Room number (e.g. 401)'),
            ),
            TextField(
              controller: floor,
              decoration: const InputDecoration(labelText: 'Floor'),
              keyboardType: TextInputType.number,
            ),
            DropdownButton<String>(
              value: catId,
              isExpanded: true,
              items: cats
                  .map((k) => DropdownMenuItem(value: k.id, child: Text(k.name)))
                  .toList(),
              onChanged: (v) => setState(() => catId = v),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(c, number.text.trim().isNotEmpty && catId != null),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await db.addRoom(
      number: number.text.trim(),
      categoryId: catId!,
      floor: int.tryParse(floor.text) ?? 1,
    );
  }

  Future<void> _addCategory(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final name = TextEditingController();
    final price = TextEditingController();
    final gst = TextEditingController(text: '12');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add room category'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
          TextField(
            controller: price,
            decoration: const InputDecoration(labelText: 'Base price / night (₹)'),
            keyboardType: TextInputType.number,
          ),
          TextField(
            controller: gst,
            decoration: const InputDecoration(labelText: 'GST % (12 if ≤ ₹7,500, else 18)'),
            keyboardType: TextInputType.number,
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(c, name.text.trim().isNotEmpty),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await db.addCategory(
      name: name.text.trim(),
      basePrice: double.tryParse(price.text) ?? 0,
      gstRate: double.tryParse(gst.text) ?? 12,
    );
  }
}
