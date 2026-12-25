import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/auth_provider.dart';
import '../providers/time_format_provider.dart';
import '../utils/payment_method.dart';
import '../utils/time_format.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});

  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsState();
}

class _PaymentsState extends ConsumerState<PaymentsScreen> {
  int _version = 0;

  void _refresh() => setState(() => _version++);

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final db = ref.watch(dbProvider);
    final use24Async = ref.watch(timeFormatProvider);
    final use24 = use24Async.asData?.value ?? false;
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payments & receipts'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder(
        key: ValueKey<int>(_version),
        future: db.client
            .from('payment')
            .select()
            .order('paid_at', ascending: false)
            .limit(500),
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorState(message: '${snap.error}', onRetry: _refresh);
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
                          final color = PaymentMethod.color(method);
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
                                    child: Icon(PaymentMethod.icon(method),
                                        color: color, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Receipt #${p['receipt_no']} — ${PaymentMethod.label(method)}',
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
                                          TimeFormat.format(DateTime.parse(
                                              p['paid_at'] as String),
                                              use24: use24),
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
