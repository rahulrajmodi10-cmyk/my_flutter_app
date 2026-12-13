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
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = (snap.data as List).cast<Map<String, dynamic>>();
          final today = rows.fold<double>(0, (s, p) {
            final d = DateTime.parse(p['paid_at'] as String);
            final n = DateTime.now();
            return s + (d.year == n.year && d.month == n.month && d.day == n.day
                ? (p['amount'] as num).toDouble()
                : 0);
          });
          return Column(children: [
            ListTile(
              title: const Text("Today's collection"),
              trailing: Text(inr.format(today), style: const TextStyle(fontWeight: FontWeight.bold)),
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
