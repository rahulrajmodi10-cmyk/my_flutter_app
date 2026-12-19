import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

class PaymentsScreen extends ConsumerWidget {
  const PaymentsScreen({super.key});

  IconData _methodIcon(String method) => switch (method.toLowerCase()) {
        'cash' => Icons.payments_outlined,
        'card' => Icons.credit_card_rounded,
        'upi' => Icons.qr_code_2_rounded,
        'bank' => Icons.account_balance_outlined,
        _ => Icons.receipt_long_outlined,
      };

  Color _methodColor(String method) => switch (method.toLowerCase()) {
        'cash' => AppColors.success,
        'card' => AppColors.info,
        'upi' => AppColors.navy,
        'bank' => AppColors.cleaning,
        _ => AppColors.textMuted,
      };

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
            return AppErrorState(message: '${snap.error}');
          }
          if (!snap.hasData) {
            return const AppLoading(label: 'Loading payments…');
          }
          final rows = (snap.data as List).cast<Map<String, dynamic>>();
          // Today's total comes from its own bounded query (local-day bounds
          // in UTC ISO), not from summing the latest-200 list — which would
          // silently undercount once more than 200 payments exist.
          final now = DateTime.now();
          // Local calendar day, expressed in UTC for the timestamptz column.
          final startOfDay = DateTime(now.year, now.month, now.day).toUtc();
          final endOfDay = startOfDay.add(const Duration(days: 1));
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: FutureBuilder<List<dynamic>>(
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
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.navy, AppColors.navyLight],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.navy.withValues(alpha: 0.22),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  "TODAY'S COLLECTION",
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  today == null ? '…' : inr.format(today),
                                  style: const TextStyle(
                                    color: AppColors.gold,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  DateFormat('EEEE, d MMMM').format(now),
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(
                              Icons.payments_rounded,
                              color: AppColors.gold,
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? const AppEmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'No payments yet',
                        message:
                            'Payments taken from a guest folio appear here as receipts.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                        itemCount: rows.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (c, i) {
                          if (i == 0) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Row(
                                children: [
                                  Text(
                                    'Recent receipts',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${rows.length} shown',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }
                          final p = rows[i - 1];
                          final method = (p['method'] ?? 'cash').toString();
                          final color = _methodColor(method);
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Icon(_methodIcon(method),
                                        color: color, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Receipt #${p['receipt_no']} — $method',
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          DateFormat('dd-MM-yyyy HH:mm').format(
                                              DateTime.parse(
                                                  p['paid_at'] as String)),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    inr.format(
                                        (p['amount'] as num).toDouble()),
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.success,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
