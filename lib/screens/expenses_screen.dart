import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/expense.dart';
import '../providers/auth_provider.dart';
import '../providers/time_format_provider.dart';
import '../theme/app_theme.dart';
import '../utils/payment_method.dart';
import '../utils/time_format.dart';
import '../widgets/ui_kit.dart';

/// Expenses and payment-mode tracking (admin and reception).
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  String? _methodFilter; // null = all

  Future<void> _addExpense() async {
    final db = ref.read(dbProvider);
    String category = 'other';
    String method = 'cash';
    String? dialogError;
    final description = TextEditingController();
    final amountCtrl = TextEditingController();
    final today = DateTime.now();
    final result = await showDialog<_ExpenseDraft?>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Add expense'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  items: _expenseCategories
                      .map((k) => DropdownMenuItem(
                            value: k,
                            child: Text(_categoryLabel(k)),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => category = v!),
                  decoration: const InputDecoration(labelText: 'Category'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: description,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Amount (₹)'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  items: PaymentMethod.all
                      .map((m) => DropdownMenuItem(
                            value: m,
                            child: Text(PaymentMethod.label(m)),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => method = v!),
                  decoration: const InputDecoration(labelText: 'Payment mode'),
                ),
                if (dialogError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(dialogError!,
                        style: const TextStyle(color: Colors.red, fontSize: 12)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final v = double.tryParse(amountCtrl.text.trim());
                if (description.text.trim().isEmpty) {
                  setState(() => dialogError = 'Enter a description');
                } else if (v == null || v <= 0) {
                  setState(() => dialogError = 'Enter an amount greater than 0');
                } else {
                  Navigator.pop(c, _ExpenseDraft(
                    category: category,
                    description: description.text.trim(),
                    amount: v,
                    method: method,
                    incurredAt: today,
                  ));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    description.dispose();
    amountCtrl.dispose();
    if (result == null || !mounted) return;
    try {
      await db.addExpense(
        category: result.category,
        description: result.description,
        amount: result.amount,
        method: result.method,
        incurredAt: result.incurredAt,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expense recorded')),
      );
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save expense: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider);
    final use24Async = ref.watch(timeFormatProvider);
    final use24 = use24Async.asData?.value ?? false;
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final startOfMonth = DateTime(now.year, now.month, 1);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Expenses & payment modes'),
        actions: [
          IconButton(
            tooltip: 'Add expense',
            onPressed: _addExpense,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<Expense>>(
        future: db.expenses(limit: 100),
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorState(
              message: '${snap.error}',
              onRetry: () => setState(() {}),
            );
          }
          if (!snap.hasData) return const AppLoading(label: 'Loading expenses…');
          final list = snap.data!;
          final todayTotal = list
              .where((e) =>
                  e.incurredAt.year == startOfDay.year &&
                  e.incurredAt.month == startOfDay.month &&
                  e.incurredAt.day == startOfDay.day)
              .fold<double>(0, (s, e) => s + e.amount);
          final monthTotal = list
              .where((e) => e.incurredAt.isAfter(startOfMonth.subtract(const Duration(milliseconds: 1))))
              .fold<double>(0, (s, e) => s + e.amount);
          final totalsByMethod = <String, double>{};
          for (final e in list) {
            totalsByMethod[e.method] = (totalsByMethod[e.method] ?? 0) + e.amount;
          }

          final filtered = _methodFilter == null
              ? list
              : list.where((e) => e.method == _methodFilter).toList();

          return RefreshIndicator(
            onRefresh: () async => setState(() {}),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                // Hero
                Container(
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'EXPENSES THIS MONTH',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        inr.format(monthTotal),
                        style: const TextStyle(
                          color: AppColors.gold,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Today: ${inr.format(todayTotal)}  •  ${list.length} expense${list.length == 1 ? '' : 's'}',
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                // Payment-mode summary chips
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ModeChip(
                      label: 'All',
                      value: inr.format(totalsByMethod.values.fold<double>(0, (s, e) => s + e)),
                      selected: _methodFilter == null,
                      onTap: () => setState(() => _methodFilter = null),
                    ),
                    for (final m in PaymentMethod.all)
                      if (totalsByMethod.containsKey(m))
                        _ModeChip(
                          label: PaymentMethod.label(m),
                          value: inr.format(totalsByMethod[m]!),
                          selected: _methodFilter == m,
                          onTap: () => setState(() => _methodFilter = m),
                        ),
                  ],
                ),
                const SizedBox(height: 14),
                // Expense list
                if (filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text(
                        'No expenses recorded yet',
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    ),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < filtered.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: PaymentMethod.color(filtered[i].method).withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    PaymentMethod.icon(filtered[i].method),
                                    color: PaymentMethod.color(filtered[i].method),
                                    size: 19,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        filtered[i].description,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.navy,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${_categoryLabel(filtered[i].category)} • ${PaymentMethod.label(filtered[i].method)} • ${TimeFormat.format(filtered[i].incurredAt, use24: use24)}',
                                        style: const TextStyle(fontSize: 11.5,
                                            color: AppColors.textMuted),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  inr.format(filtered[i].amount),
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.success,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _addExpense,
                  icon: const Icon(Icons.add_shopping_cart_rounded),
                  label: const Text('Add expense'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

const _expenseCategories = [
  'utilities',
  'supplies',
  'maintenance',
  'cleaning',
  'salary',
  'transport',
  'other',
];

String _categoryLabel(String category) => const {
      'utilities': 'Utilities',
      'supplies': 'Supplies',
      'maintenance': 'Maintenance',
      'cleaning': 'Cleaning',
      'salary': 'Salary',
      'transport': 'Transport',
      'other': 'Other',
    }[category] ??
    category.toUpperCase();

class _ExpenseDraft {
  final String category;
  final String description;
  final double amount;
  final String method;
  final DateTime incurredAt;

  const _ExpenseDraft({
    required this.category,
    required this.description,
    required this.amount,
    required this.method,
    required this.incurredAt,
  });
}

class _ModeChip extends StatelessWidget {
  final String label;
  final String value;
  final bool selected;
  final VoidCallback onTap;

  const _ModeChip({
    required this.label,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.navy : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? AppColors.navy : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : AppColors.navy,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
                color: selected ? AppColors.gold : AppColors.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
