import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../services/db_service.dart';
import '../theme/app_theme.dart';
import '../widgets/room_card.dart';
import '../widgets/ui_kit.dart';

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
        title: const Text(
          'Rooms & categories',
          style: TextStyle(fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Add room',
            onPressed: isAdmin ? () => _addRoom(context, ref) : null,
            icon: const Icon(Icons.add_home_outlined),
          ),
          IconButton(
            tooltip: 'Add category',
            onPressed: isAdmin ? () => _addCategory(context, ref) : null,
            icon: const Icon(Icons.category_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          cats.when(
            data: (list) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: list
                      .map((c) => Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.meeting_room_outlined,
                                  size: 14,
                                  color: AppColors.navy,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '${c.name} — ₹${c.basePrice.toStringAsFixed(0)} · +${c.gstRate}% GST',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.navy,
                                  ),
                                ),
                              ],
                            ),
                          ))
                      .toList(),
                ),
              ),
            ),
            loading: () => const LinearProgressIndicator(minHeight: 2),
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
                    padding: const EdgeInsets.only(bottom: 32),
                    children: [
                      for (final f in floors) ...[
                        _FloorHeader(
                          floor: f,
                          count: byFloor[f]!.length,
                          onAdd: isAdmin
                              ? () => _addRoom(context, ref, floor: f)
                              : null,
                        ),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 144,
                            childAspectRatio: 0.86,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                          itemCount: byFloor[f]!.length,
                          itemBuilder: (c, i) => RoomCard(
                            item: byFloor[f]![i],
                            onTap: () =>
                                _roomMenu(context, ref, byFloor[f]![i]),
                          ),
                        ),
                      ],
                      if (floors.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(32),
                          child: AppEmptyState(
                            icon: Icons.meeting_room_outlined,
                            title: 'No rooms yet',
                            message:
                                'Add a category, then add rooms to get started.',
                          ),
                        ),
                    ],
                  ),
                );
              },
              loading: () => const AppLoading(label: 'Loading rooms…'),
              error: (e, _) => AppErrorState(
                message: '$e',
                onRetry: () => ref.invalidate(roomBoardProvider),
              ),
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
                      child: Text(
                        'Room ${item.room.number}',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                    StatusPill(
                      label: statusLabel(item.room.status),
                      color: statusColor(item.room.status),
                    ),
                  ],
                ),
              ),
              const Divider(height: 8),
              if (item.room.status != 'occupied')
                for (final s in const [
                  'available',
                  'cleaning',
                  'maintenance',
                  'blocked'
                ])
                  ListTile(
                    leading: Icon(statusIcon(s),
                        color: statusColor(s)),
                    title: Text(
                      'Set ${statusLabel(s).toLowerCase()}${item.room.status == s ? ' (current)' : ''}',
                    ),
                    onTap: () => Navigator.pop(c, s),
                  )
              else
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Guest in-house — status cannot be changed here.',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                ),
              if (isAdmin)
                ListTile(
                  leading: const Icon(Icons.currency_rupee_rounded,
                      color: AppColors.navy),
                  title: Text(
                    'Set rate override (now ₹${item.price.toStringAsFixed(0)})',
                  ),
                  onTap: () => Navigator.pop(c, 'price'),
                ),
              if (isAdmin)
                ListTile(
                  leading: const Icon(Icons.edit_outlined, color: AppColors.navy),
                  title: const Text('Edit room details'),
                  onTap: () => Navigator.pop(c, 'edit'),
                ),
              if (isAdmin)
                ListTile(
                  leading:
                      const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                  title: const Text(
                    'Delete room',
                    style: TextStyle(color: AppColors.danger),
                  ),
                  onTap: () => Navigator.pop(c, 'delete'),
                ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !isAdmin) return;
    if (!context.mounted) return;
    if (action == 'price') {
      await _editRateOverride(context, ref, item);
      return;
    }
    if (action == 'edit') {
      await _editRoom(context, ref, item);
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
        if (await db.roomHasBookings(item.room.id)) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'This room has booking history and cannot be deleted. '
                  'Use “Edit room details” to renumber or move it.',
                ),
                duration: Duration(seconds: 6),
              ),
            );
          }
          return;
        }
        await db.deleteRoom(item.room.id);
        ref.invalidate(roomsProvider);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Room ${item.room.number} deleted')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(DbService.friendlyRoomError(e)),
              duration: const Duration(seconds: 8),
            ),
          );
        }
      }
      return;
    }
    await db.setRoomStatus(item.room.id, action);
  }

  /// Edit a room's number, floor and category — the admin can adjust the room
  /// inventory without deleting booking history.
  Future<void> _editRoom(
      BuildContext context, WidgetRef ref, RoomWithCategory item) async {
    final db = ref.read(dbProvider);
    final cats = await ref.read(categoriesProvider.future);
    if (!context.mounted) return;
    if (cats.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create a room category first')),
      );
      return;
    }

    final number = TextEditingController(text: item.room.number);
    final floorCtl = TextEditingController(text: '${item.room.floor}');
    String catId = cats.any((c) => c.id == item.room.categoryId)
        ? item.room.categoryId
        : cats.first.id;
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: Text('Edit room ${item.room.number}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: number,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Room number'),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: floorCtl,
              decoration: const InputDecoration(labelText: 'Floor'),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: catId,
              isExpanded: true,
              items: cats
                  .map((k) => DropdownMenuItem(value: k.id, child: Text(k.name)))
                  .toList(),
              onChanged: (v) => setState(() => catId = v ?? cats.first.id),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final f = int.tryParse(floorCtl.text.trim());
                if (number.text.trim().isEmpty) {
                  setState(() => error = 'Room number is required');
                } else if (f == null || f < 0) {
                  setState(() => error = 'Enter a valid floor (0 or more)');
                } else {
                  Navigator.pop(c, true);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    final newNumber = number.text.trim();
    final newFloor = int.tryParse(floorCtl.text.trim()) ?? item.room.floor;
    final newCategory = catId;
    number.dispose();
    floorCtl.dispose();
    if (ok != true || !context.mounted) return;

    try {
      await db.updateRoom(
        item.room.id,
        number: newNumber,
        categoryId: newCategory,
        floor: newFloor,
      );
      ref.invalidate(roomsProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Room $newNumber updated')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(DbService.friendlyRoomError(e)),
            duration: const Duration(seconds: 8),
          ),
        );
      }
    }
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
    if (!context.mounted) return;
    if (cats.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create a room category first')),
      );
      return;
    }
    final number = TextEditingController();
    final floorCtl = TextEditingController(text: '${floor ?? 1}');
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
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: floorCtl,
              decoration: const InputDecoration(labelText: 'Floor'),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: catId,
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
                final f = int.tryParse(floorCtl.text.trim());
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
    final floorValue = int.tryParse(floorCtl.text.trim()) ?? (floor ?? 1);
    final selectedCatId = catId;
    number.dispose();
    floorCtl.dispose();
    if (ok != true || !context.mounted) return;
    try {
      await db.addRoom(
        number: roomNumber,
        categoryId: selectedCatId!,
        floor: floorValue,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(DbService.friendlyRoomError(e))),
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
            const SizedBox(height: 12),
            TextField(
              controller: price,
              decoration: const InputDecoration(labelText: 'Base price / night (₹)'),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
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

class _FloorHeader extends StatelessWidget {
  final int floor;
  final int count;
  final VoidCallback? onAdd;
  const _FloorHeader({required this.floor, required this.count, this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 14, 10),
      child: Row(
        children: [
          Text(
            'Floor $floor',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.goldSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '$count rooms',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
          ),
          const Spacer(),
          if (onAdd != null)
            TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add room'),
            ),
        ],
      ),
    );
  }
}
