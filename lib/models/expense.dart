class Expense {
  final String id;
  final String category;
  final String description;
  final double amount;
  final String method; // cash | upi | card | bank | other
  final DateTime incurredAt;

  const Expense({
    required this.id,
    required this.category,
    required this.description,
    required this.amount,
    required this.method,
    required this.incurredAt,
  });

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
        id: json['id'] as String,
        category: json['category'] as String,
        description: json['description'] as String,
        amount: (json['amount'] as num).toDouble(),
        method: (json['method'] ?? 'other').toString(),
        incurredAt: DateTime.parse(json['incurred_at'] as String),
      );

  Map<String, dynamic> toInsert() => {
        'category': category,
        'description': description,
        'amount': amount,
        'method': method,
        'incurred_at': incurredAt.toIso8601String(),
      };
}
