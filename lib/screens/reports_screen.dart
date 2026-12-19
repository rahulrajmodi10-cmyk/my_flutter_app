import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    // Local-day bounds as UTC ISO timestamps. Bare 'yyyy-MM-dd' strings were
    // compared at the DB session's (UTC) midnight, shifting "today" by hours.
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day).toUtc();
    final endOfDay = startOfDay.add(const Duration(days: 1));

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
            error: (e, _) => ListTile(
              leading: const Icon(Icons.hotel),
              title: const Text('Current occupancy'),
              trailing: Text('Error: $e'),
            ),
          ),
          FutureBuilder(
            future: db.client
                .from('payment')
                .select('amount, paid_at')
                .gte('paid_at', startOfDay.toIso8601String())
                .lt('paid_at', endOfDay.toIso8601String()),
            builder: (c, snap) {
              if (snap.hasError) {
                return ListTile(
                  leading: const Icon(Icons.payments),
                  title: const Text("Today's sales"),
                  trailing: Text('Error: ${snap.error}'),
                );
              }
              final total = snap.hasData
                  ? (snap.data as List).fold<double>(0, (s, p) => s + (p['amount'] as num).toDouble())
                  : 0.0;
              return ListTile(
                leading: const Icon(Icons.payments),
                title: const Text("Today's sales"),
                trailing: Text(snap.hasData ? inr.format(total) : '…'),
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
              trailing: Text(snap.hasError
                  ? 'Error'
                  : '${snap.hasData ? (snap.data as List).length : '…'}'),
            ),
          ),
        ],
      ),
    );
  }
}
