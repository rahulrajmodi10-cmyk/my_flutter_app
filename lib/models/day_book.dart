import '../utils/payment_method.dart';
import 'cash_handover.dart';

/// One line in the Day Book: either a guest receipt (payment) or a hotel
/// expense. Kept UI-agnostic so the same data drives the screen and the PDF.
class DayBookEntry {
  final String id;
  final String title;
  final String subtitle;
  final String method;
  final double amount;
  final DateTime at;
  final String reference;
  final int? receiptNo;
  final bool isExpense;

  const DayBookEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.method,
    required this.amount,
    required this.at,
    required this.reference,
    this.receiptNo,
    required this.isExpense,
  });

  String get methodLabel => PaymentMethod.label(method);
}

/// Money summary for one calendar day.
class DayBookTotals {
  final Map<String, double> collections;
  final Map<String, double> expenses;

  const DayBookTotals({required this.collections, required this.expenses});

  double get collectionTotal => _sum(collections);
  double get expenseTotal => _sum(expenses);
  double get net => collectionTotal - expenseTotal;
  double get cashCollected => collections['cash'] ?? 0;
  double get cashSpent => expenses['cash'] ?? 0;

  /// Cash movement for the day. This is not a physical till balance: the app
  /// does not store an opening balance, so the Day Book labels it as movement.
  double get cashMovement => cashCollected - cashSpent;

  double collectionFor(String method) => collections[method] ?? 0;
  double expenseFor(String method) => expenses[method] ?? 0;
  double netFor(String method) => collectionFor(method) - expenseFor(method);

  static double _sum(Map<String, double> map) =>
      map.values.fold<double>(0, (s, v) => s + v);
}

/// Auto-reconciled Day Book for a single date.
class DayBookData {
  final DateTime date;
  final List<DayBookEntry> receipts;
  final List<DayBookEntry> expenseEntries;
  final DayBookTotals totals;
  final int arrivals;
  final int departures;
  final int inHouse;
  final int chargesPosted;
  final double chargesAmount;
  final List<String> issues;
  final CashHandover? cashHandover;
  final double suggestedOpeningCash;
  final bool gstApplicable;
  /// Exact opening and closing clock times of the reporting window.
  final DateTime? openingAt;
  final DateTime? closingAt;

  const DayBookData({
    required this.date,
    required this.receipts,
    required this.expenseEntries,
    required this.totals,
    required this.arrivals,
    required this.departures,
    required this.inHouse,
    required this.chargesPosted,
    required this.chargesAmount,
    required this.issues,
    this.cashHandover,
    this.suggestedOpeningCash = 0,
    this.gstApplicable = true,
    this.openingAt,
    this.closingAt,
  });

  bool get reconciled => issues.isEmpty;

  /// First and last recorded receipt/expense timestamp, for a live
  /// "opening / closing activity" summary.
  DateTime? get firstActivity {
    final times = [
      for (final e in receipts) e.at,
      for (final e in expenseEntries) e.at,
    ]..sort();
    return times.isEmpty ? null : times.first;
  }

  DateTime? get lastActivity {
    final times = [
      for (final e in receipts) e.at,
      for (final e in expenseEntries) e.at,
    ]..sort();
    return times.isEmpty ? null : times.last;
  }

  /// Reconcile the detailed rows against independently computed ledger
  /// totals. Mismatches are surfaced instead of being silently hidden, so the
  /// closing report can be trusted (or investigated) before it is shared.
  static DayBookData build({
    required DateTime date,
    required List<DayBookEntry> receipts,
    required List<DayBookEntry> expenseEntries,
    required int arrivals,
    required int departures,
    required int inHouse,
    required int chargesPosted,
    required double chargesAmount,
    double? declaredCollection,
    double? declaredExpense,
    CashHandover? cashHandover,
    double suggestedOpeningCash = 0,
    bool gstApplicable = true,
    DateTime? openingAt,
    DateTime? closingAt,
  }) {
    final collections = <String, double>{};
    final expenses = <String, double>{};
    final issues = <String>[];

    for (final r in receipts) {
      final m = r.method.toLowerCase();
      collections[m] = (collections[m] ?? 0) + r.amount;
      if (!PaymentMethod.all.contains(m)) {
        issues.add(
          'Unknown payment method "$m" on receipt #${r.receiptNo ?? '-'}',
        );
      }
      if (r.amount <= 0) {
        issues.add('Receipt #${r.receiptNo ?? '-'} has a non-positive amount');
      }
    }
    for (final e in expenseEntries) {
      final m = e.method.toLowerCase();
      expenses[m] = (expenses[m] ?? 0) + e.amount;
      if (!PaymentMethod.all.contains(m)) {
        issues.add('Unknown payment method "$m" on expense ${e.reference}');
      }
      if (e.amount <= 0) {
        issues.add('Expense ${e.reference} has a non-positive amount');
      }
    }

    // Duplicate receipt numbers on the same day are a real posting fault;
    // gaps are not (numbers can be used on other days or voided).
    final seen = <int>{};
    for (final r in receipts) {
      final n = r.receiptNo;
      if (n == null) continue;
      if (!seen.add(n)) issues.add('Duplicate receipt number #$n');
    }

    final totals = DayBookTotals(collections: collections, expenses: expenses);
    if (declaredCollection != null &&
        _diff(totals.collectionTotal, declaredCollection) > 0.01) {
      issues.add(
        'Collection mismatch: receipts ${totals.collectionTotal.toStringAsFixed(2)} '
        'vs ledger ${declaredCollection.toStringAsFixed(2)}',
      );
    }
    if (declaredExpense != null &&
        _diff(totals.expenseTotal, declaredExpense) > 0.01) {
      issues.add(
        'Expense mismatch: entries ${totals.expenseTotal.toStringAsFixed(2)} '
        'vs ledger ${declaredExpense.toStringAsFixed(2)}',
      );
    }

    return DayBookData(
      date: date,
      receipts: receipts,
      expenseEntries: expenseEntries,
      totals: totals,
      arrivals: arrivals,
      departures: departures,
      inHouse: inHouse,
      chargesPosted: chargesPosted,
      chargesAmount: chargesAmount,
      issues: issues,
      cashHandover: cashHandover,
      suggestedOpeningCash: suggestedOpeningCash,
      gstApplicable: gstApplicable,
      openingAt: openingAt,
      closingAt: closingAt,
    );
  }

  static double _diff(double a, double b) => (a - b).abs();
}
