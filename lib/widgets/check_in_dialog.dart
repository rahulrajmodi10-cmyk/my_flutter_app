import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../utils/payment_method.dart';
import '../utils/time_format.dart';

/// Details captured when checking a guest in.
class CheckInDetails {
  final DateTime actualCheckInAt;
  final double amount;
  final String method;

  const CheckInDetails({
    required this.actualCheckInAt,
    required this.amount,
    required this.method,
  });
}

/// Shared check-in dialog: editable actual check-in time plus Cash / UPI
/// selection for the amount collected at check-in (prefilled with advance).
Future<CheckInDetails?> showCheckInDialog(
  BuildContext context, {
  required bool use24,
  String? guestName,
  String? roomNumber,
  DateTime? initialTime,
  double initialAmount = 0,
  String initialMethod = 'cash',
}) {
  const methods = ['cash', 'upi'];
  var time = initialTime ?? DateTime.now();
  var method = methods.contains(initialMethod) ? initialMethod : 'cash';
  final amountController = TextEditingController(
    text:
        initialAmount > 0
            ? (initialAmount == initialAmount.roundToDouble()
                ? initialAmount.toStringAsFixed(0)
                : initialAmount.toString())
            : '',
  );

  return showDialog<CheckInDetails>(
    context: context,
    builder:
        (c) => StatefulBuilder(
          builder:
              (c, setD) => AlertDialog(
                title: const Text('Check in guest?'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Check in ${guestName ?? 'this guest'}${roomNumber == null ? '' : ' to Room $roomNumber'}? '
                      'A folio will be opened.',
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.schedule_rounded,
                        color: AppColors.navy,
                      ),
                      title: const Text(
                        'Actual check-in time',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        TimeFormat.format(time, use24: use24),
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      trailing: TextButton(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: c,
                            initialDate: time,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                          );
                          if (d == null || !c.mounted) return;
                          final t = await showTimePicker(
                            context: c,
                            initialTime: TimeOfDay.fromDateTime(time),
                          );
                          if (t == null || !c.mounted) return;
                          setD(
                            () =>
                                time = DateTime(
                                  d.year,
                                  d.month,
                                  d.day,
                                  t.hour,
                                  t.minute,
                                ),
                          );
                        },
                        child: const Text('Change'),
                      ),
                    ),
                    const Text(
                      'Use back date/time if you are entering this later.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Payment at check-in',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: [
                        ButtonSegment(
                          value: 'cash',
                          label: Text(PaymentMethod.label('cash')),
                          icon: Icon(PaymentMethod.icon('cash'), size: 18),
                        ),
                        ButtonSegment(
                          value: 'upi',
                          label: Text(PaymentMethod.label('upi')),
                          icon: Icon(PaymentMethod.icon('upi'), size: 18),
                        ),
                      ],
                      selected: {method},
                      onSelectionChanged: (s) {
                        if (s.isEmpty) return;
                        setD(() => method = s.first);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Amount collected now (₹)',
                        hintText: 'Leave blank or 0 for no payment',
                        prefixText: '₹ ',
                        helperText: 'Posted as the first receipt on the folio',
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () {
                      final text = amountController.text.trim().replaceAll(
                        ',',
                        '',
                      );
                      final amount = text.isEmpty ? 0.0 : double.tryParse(text);
                      if (amount == null || amount < 0) {
                        ScaffoldMessenger.of(c).showSnackBar(
                          const SnackBar(
                            content: Text('Enter 0 or a positive amount'),
                          ),
                        );
                        return;
                      }
                      Navigator.pop(
                        c,
                        CheckInDetails(
                          actualCheckInAt: time,
                          amount: amount,
                          method: method,
                        ),
                      );
                    },
                    child: const Text('Check in'),
                  ),
                ],
              ),
        ),
  );
}
