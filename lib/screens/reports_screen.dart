import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';

/// Daily reports: occupancy, sales, outstanding.
class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);
    final board = ref.watch(roomBoardProvider);
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final today = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(today);

    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          board.when(
            data: (rooms) {
              final occ = rooms.where((r) => r.room.status == 'occupied').length;
              return ListTile(
                leading: const Icon(Icons.hotel),
                title: const Text('Current occupancy'),
                trailing: Text('${rooms.isEmpty ? 0 : (occ / rooms.length * 100).toStringAsFixed(1)}% ($occ/${rooms.length})'),
              );
            },
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => const SizedBox.shrink(),
          ),
          FutureBuilder(
            future: db.client
                .from('payment')
                .select('amount, paid_at')
                .gte('paid_at', todayStr)
                .lt('paid_at', DateFormat('yyyy-MM-dd').format(today.add(const Duration(days: 1)))),
            builder: (c, snap) {
              final total = snap.hasData
                  ? (snap.data as List).fold<double>(0, (s, p) => s + (p['amount'] as num).toDouble())
                  : 0.0;
              return ListTile(
                leading: const Icon(Icons.payments),
                title: const Text("Today's sales"),
                trailing: Text(inr.format(total)),
              );
            },
          ),
          FutureBuilder(
            future: db.client
                .from('booking')
                .select('id')
                .eq('status', 'checked-in'),
            builder: (c, snap) => ListTile(
              leading: const Icon(Icons.bed),
              title: const Text('In-house now'),
              trailing: Text('${snap.hasData ? (snap.data as List).length : 0}'),
            ),
          ),
        ],
      ),
    );
  }
}
