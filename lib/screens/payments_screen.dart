import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/auth_provider.dart';

class PaymentsScreen extends ConsumerWidget {
  const PaymentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    return Scaffold(
      appBar: AppBar(title: const Text('Payments & receipts')),
      body: FutureBuilder(
        future: db.client
            .from('payment')
            .select()
            .order('paid_at', ascending: false)
            .limit(200),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Error loading payments: ${snap.error}'));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = (snap.data as List).cast<Map<String, dynamic>>();
          // Today's total comes from its own bounded query (local-day bounds
          // in UTC ISO), not from summing the latest-200 list — which would
          // silently undercount once more than 200 payments exist.
          final now = DateTime.now();
          // Local calendar day, expressed in UTC for the timestamptz column.
          final startOfDay = DateTime(now.year, now.month, now.day).toUtc();
          final endOfDay = startOfDay.add(const Duration(days: 1));
          return Column(children: [
            FutureBuilder<List<dynamic>>(
              future: db.client
                  .from('payment')
                  .select('amount')
                  .gte('paid_at', startOfDay.toIso8601String())
                  .lt('paid_at', endOfDay.toIso8601String()),
              builder: (c, todaySnap) {
                final today = todaySnap.hasData
                    ? (todaySnap.data as List).fold<double>(
                        0, (s, p) => s + (p['amount'] as num).toDouble())
                    : null;
                return ListTile(
                  title: const Text("Today's collection"),
                  trailing: Text(
                    today == null ? '…' : inr.format(today),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                );
              },
            ),
            const Divider(),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (c, i) {
                  final p = rows[i];
                  return ListTile(
                    title: Text('Receipt #${p['receipt_no']} — ${p['method']}'),
                    subtitle: Text(DateFormat('dd-MM-yyyy HH:mm').format(DateTime.parse(p['paid_at'] as String))),
                    trailing: Text(inr.format((p['amount'] as num).toDouble())),
                  );
                },
              ),
            ),
          ]);
        },
      ),
    );
  }
}
