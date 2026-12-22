/// Daily cash handover to the owner, recorded from the Day Book.
class CashHandover {
  final String? id;
  final DateTime date;
  final double openingCash;
  final double cashCollected;
  final double cashExpenses;
  final double expectedClosing;
  final double countedClosing;
  final double handoverAmount;
  final bool gstApplicable;
  final String note;
  final DateTime? updatedAt;

  const CashHandover({
    this.id,
    required this.date,
    required this.openingCash,
    required this.cashCollected,
    required this.cashExpenses,
    required this.expectedClosing,
    required this.countedClosing,
    required this.handoverAmount,
    required this.gstApplicable,
    this.note = '',
    this.updatedAt,
  });

  factory CashHandover.fromJson(Map<String, dynamic> json) => CashHandover(
    id: json['id'] as String?,
    date: DateTime.parse(json['handover_date'] as String),
    openingCash: _num(json['opening_cash']),
    cashCollected: _num(json['cash_collected']),
    cashExpenses: _num(json['cash_expenses']),
    expectedClosing: _num(json['expected_closing']),
    countedClosing: _num(json['counted_closing']),
    handoverAmount: _num(json['handover_amount']),
    gstApplicable: (json['gst_applicable'] as bool?) ?? true,
    note: (json['note'] as String?) ?? '',
    updatedAt: json['updated_at'] == null
        ? null
        : DateTime.parse(json['updated_at'] as String),
  );

  static double _num(Object? value) => (value as num?)?.toDouble() ?? 0;
}
