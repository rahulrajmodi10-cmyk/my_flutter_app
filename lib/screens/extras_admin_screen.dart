import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

/// Admin: billable extras (food, laundry, …) with price + GST rate.
class ExtrasAdminScreen extends ConsumerWidget {
  const ExtrasAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final extras = ref.watch(extrasProvider);
    final isAdmin = ref.watch(staffProvider).asData?.value?.isAdmin ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Extras')),
      body: extras.when(
        data: (list) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(extrasProvider),
          child: list.isEmpty
              ? ListView(
                  children: const [
                    SizedBox(height: 120),
                    AppEmptyState(
                      icon: Icons.restaurant_outlined,
                      title: 'No extras yet',
                      message:
                          'Add food, laundry or other billable add-ons with their GST rates.',
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final e = list[i];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.goldSoft,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: const Icon(
                                Icons.room_service_outlined,
                                color: AppColors.navy,
                                size: 21,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    e.name,
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'SAC ${e.sacCode} · ${e.gstRate}% GST',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '₹${e.price.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy,
                              ),
                            ),
                            if (isAdmin)
                              IconButton(
                                tooltip: 'Delete extra',
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppColors.danger,
                                  size: 21,
                                ),
                                onPressed: () =>
                                    _delete(context, ref, e.id, e.name),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        loading: () => const AppLoading(label: 'Loading extras…'),
        error: (e, _) => AppErrorState(
          message: '$e',
          onRetry: () => ref.invalidate(extrasProvider),
        ),
      ),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _addExtra(context, ref),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add extra'),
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
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: price,
              decoration: const InputDecoration(labelText: 'Price (₹)'),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: gst,
              decoration: const InputDecoration(labelText: 'GST %'),
              keyboardType: TextInputType.number,
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
            child: const Text('Add'),
          ),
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
    name.dispose();
    price.dispose();
    gst.dispose();
    ref.invalidate(extrasProvider);
  }

  Future<void> _delete(
      BuildContext context, WidgetRef ref, String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete "$name"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 42),
              backgroundColor: AppColors.danger,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(dbProvider).deleteExtra(id);
    ref.invalidate(extrasProvider);
  }
}
