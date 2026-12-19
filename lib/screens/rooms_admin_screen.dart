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
    if (!isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Only admins can change room status')),
      );
      return;
    }
    final occupied = item.room.status == 'occupied';
    final action = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Room ${item.room.number} (${item.room.status})'),
        children: [
          if (occupied)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Guest in-house — status cannot be changed here.'),
            )
          else ...[
            for (final s in ['available', 'cleaning', 'maintenance', 'blocked'])
              if (s != item.room.status)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, s),
                  child: Text('Set $s'),
                ),
          ],
        ],
      ),
    );
    if (action == null || !context.mounted) return;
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

  Future<void> _addRoom(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final cats = await ref.read(categoriesProvider.future);
    if (!context.mounted) return;
    if (cats.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create a room category first')),
      );
      return;
    }
    final number = TextEditingController();
    final floor = TextEditingController(text: '1');
    String? catId = cats.first.id;
    String? error;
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
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final f = int.tryParse(floor.text.trim());
                if (number.text.trim().isEmpty) {
                  setState(() => error = 'Room number is required');
                } else if (f == null || f < 0) {
                  setState(() => error = 'Enter a valid floor (0 or more)');
                } else if (catId == null) {
                  setState(() => error = 'Select a category');
                } else {
                  Navigator.pop(c, true);
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final roomNumber = number.text.trim();
    final floorValue = int.tryParse(floor.text.trim()) ?? 1;
    final selectedCatId = catId;
    number.dispose();
    floor.dispose();
    if (ok != true || !context.mounted) return;
    try {
      await db.addRoom(
        number: roomNumber,
        categoryId: selectedCatId!,
        floor: floorValue,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Room $roomNumber added')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add room (duplicate number?): $e')),
        );
      }
    }
  }

  Future<void> _addCategory(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final name = TextEditingController();
    final price = TextEditingController();
    final gst = TextEditingController(text: '12');
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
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
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final p = double.tryParse(price.text.trim());
                final g = double.tryParse(gst.text.trim());
                if (name.text.trim().isEmpty) {
                  setState(() => error = 'Name is required');
                } else if (p == null || p <= 0) {
                  setState(() => error = 'Base price must be greater than 0');
                } else if (g == null || g < 0 || g > 100) {
                  setState(() => error = 'GST % must be between 0 and 100');
                } else {
                  Navigator.pop(c, true);
                }
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final catName = name.text.trim();
    final basePrice = double.tryParse(price.text.trim()) ?? 0;
    final gstRate = double.tryParse(gst.text.trim()) ?? 12;
    name.dispose();
    price.dispose();
    gst.dispose();
    if (ok != true || !context.mounted) return;
    try {
      await db.addCategory(
        name: catName,
        basePrice: basePrice,
        gstRate: gstRate,
      );
      ref.invalidate(categoriesProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Category $catName added')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add category (duplicate name?): $e')),
        );
      }
    }
  }
}
