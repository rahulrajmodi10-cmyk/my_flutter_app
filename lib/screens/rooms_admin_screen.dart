import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../widgets/room_card.dart';

/// Admin: manage rooms and categories (admin role enforced by RLS too).
/// Rooms are grouped by floor; each floor header has an add button, and a
/// room's menu lets the admin change its status or delete it.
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
              data: (rooms) {
                final byFloor = <int, List<RoomWithCategory>>{};
                for (final r in rooms) {
                  (byFloor[r.room.floor] ??= []).add(r);
                }
                final floors = byFloor.keys.toList()..sort();
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(roomBoardProvider),
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      for (final f in floors) ...[
                        _FloorHeader(
                          floor: f,
                          count: byFloor[f]!.length,
                          onAdd: isAdmin ? () => _addRoom(context, ref, floor: f) : null,
                        ),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(8),
                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 130,
                            childAspectRatio: 0.85,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                          itemCount: byFloor[f]!.length,
                          itemBuilder: (c, i) => RoomCard(
                            item: byFloor[f]![i],
                            onTap: () => _roomMenu(context, ref, byFloor[f]![i]),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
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
          if (isAdmin)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'price'),
              child: Text(
                'Set rate override (now ₹${item.price.toStringAsFixed(0)})',
              ),
            ),
          if (isAdmin)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'delete'),
              child: const Text('Delete room', style: TextStyle(color: Colors.red)),
            ),
        ],
      ),
    );
    if (action == null || !isAdmin) return;
    if (!context.mounted) return;
    if (action == 'price') {
      await _editRateOverride(context, ref, item);
      return;
    }
    if (action == 'delete') {
      if (item.room.status == 'occupied') {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Check out the guest before deleting this room.')),
          );
        }
        return;
      }
      if (!context.mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Delete room ${item.room.number}?'),
          content: const Text('This cannot be undone. Rooms with booking history cannot be deleted.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      try {
        await db.deleteRoom(item.room.id);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Cannot delete: $e')),
          );
        }
      }
      return;
    }
    await db.setRoomStatus(item.room.id, action);
  }

  /// Override the nightly rate for one room (e.g. seasonal pricing).
  /// Leaving it empty clears the override and falls back to the category price.
  Future<void> _editRateOverride(
      BuildContext context, WidgetRef ref, RoomWithCategory item) async {
    final db = ref.read(dbProvider);
    final controller = TextEditingController(
      text: item.room.priceOverride?.toStringAsFixed(0) ?? '',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Rate override — room ${item.room.number}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Rate / night (₹)',
              helperText:
                  'Category rate is ₹${item.category.basePrice.toStringAsFixed(0)} — leave empty to use it',
              border: OutlineInputBorder(),
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final raw = controller.text.trim();
    final value = raw.isEmpty ? null : double.tryParse(raw);
    if (raw.isNotEmpty && value == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid number')),
        );
      }
      return;
    }
    try {
      await db.setRoomPriceOverride(item.room.id, value);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(value == null
                ? 'Rate override cleared — using the category rate'
                : 'Rate override set to ₹${value.toStringAsFixed(0)}'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save rate: $e')),
        );
      }
    }
  }

  Future<void> _addRoom(BuildContext context, WidgetRef ref, {int? floor}) async {
    final db = ref.read(dbProvider);
    final cats = await ref.read(categoriesProvider.future);
    if (!context.mounted || cats.isEmpty) return;
    final number = TextEditingController();
    final floorCtl = TextEditingController(text: '${floor ?? 1}');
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
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: floorCtl,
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
    try {
      await db.addRoom(
        number: number.text.trim(),
        categoryId: catId!,
        floor: int.tryParse(floorCtl.text) ?? (floor ?? 1),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add room: $e')),
        );
      }
    }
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

class _FloorHeader extends StatelessWidget {
  final int floor;
  final int count;
  final VoidCallback? onAdd;
  const _FloorHeader({required this.floor, required this.count, this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
      child: Row(
        children: [
          Text('Floor $floor', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          Text('$count rooms', style: const TextStyle(color: Colors.black54)),
          const Spacer(),
          if (onAdd != null)
            TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add room'),
            ),
        ],
      ),
    );
  }
}
