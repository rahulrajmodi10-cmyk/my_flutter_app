import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Standard payment methods, with labels/icons/colors for receipts.
class PaymentMethod {
  static const all = ['cash', 'upi', 'card', 'bank', 'other'];

  static String label(String method) => const {
        'cash': 'Cash',
        'upi': 'UPI',
        'card': 'Card',
        'bank': 'Bank',
        'other': 'Other',
      }[method.toLowerCase()] ??
      method.toUpperCase();

  static IconData icon(String method) => switch (method.toLowerCase()) {
        'cash' => Icons.payments_outlined,
        'upi' => Icons.qr_code_2_rounded,
        'card' => Icons.credit_card_rounded,
        'bank' => Icons.account_balance_outlined,
        _ => Icons.receipt_long_outlined,
      };

  static Color color(String method) => switch (method.toLowerCase()) {
        'cash' => AppColors.success,
        'upi' => AppColors.navy,
        'card' => AppColors.info,
        'bank' => AppColors.cleaning,
        _ => AppColors.textMuted,
      };
}
