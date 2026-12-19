import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';

/// Admin: billable extras (food, laundry, …) with price + GST rate.
class ExtrasAdminScreen extends ConsumerWidget {
  const ExtrasAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final extras = ref.watch(extrasProvider);
    final isAdmin = ref.watch(staffProvider).asData?.value?.isAdmin ?? false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Extras'),
        actions: [
          IconButton(
            tooltip: 'Add extra',
            onPressed: isAdmin ? () => _addExtra(context, ref) : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: extras.when(
        data: (list) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(extrasProvider),
          child: ListView(
            children: [
              for (final e in list)
                ListTile(
                  title: Text(e.name),
                  subtitle: Text('SAC ${e.sacCode} · ${e.gstRate}% GST'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('₹${e.price.toStringAsFixed(0)}'),
                      if (isAdmin)
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => _delete(context, ref, e.id, e.name),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
      floatingActionButton: isAdmin
          ? FloatingActionButton(
              onPressed: () => _addExtra(context, ref),
              child: const Icon(Icons.add),
            )
          : null,
    );
  }

  Future<void> _addExtra(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final price = TextEditingController();
    final gst = TextEditingController(text: '18');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add extra'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
          TextField(
            controller: price,
            decoration: const InputDecoration(labelText: 'Price (₹)'),
            keyboardType: TextInputType.number,
          ),
          TextField(
            controller: gst,
            decoration: const InputDecoration(labelText: 'GST %'),
            keyboardType: TextInputType.number,
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true) return;
    final db = ref.read(dbProvider);
    await db.addExtra(
      name: name.text.trim(),
      price: double.tryParse(price.text) ?? 0,
      gstRate: double.tryParse(gst.text) ?? 18,
    );
    ref.invalidate(extrasProvider);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete "$name"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(dbProvider).deleteExtra(id);
    ref.invalidate(extrasProvider);
  }
}
