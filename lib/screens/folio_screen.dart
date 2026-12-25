import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../models/booking.dart';
import '../models/guest.dart';
import '../models/property.dart';
import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../services/invoice_service.dart';
import '../services/receipt_service.dart';
import '../providers/time_format_provider.dart';
import '../utils/payment_method.dart';
import '../utils/time_format.dart';
import '../theme/app_theme.dart';
import '../utils/share_pdf.dart';
import '../widgets/ui_kit.dart';

/// Folio for one stay: charges (room + extras) incl. GST, payments, invoice.
///
/// The balance is tax-inclusive (charges + GST − payments), matching the GST
/// invoice total. Check-out is blocked while money is owed. Only one invoice
/// can ever be issued per folio (checked here, atomic RPC + unique folio_id
/// in the DB), and issuing generates/uploads/shares the PDF.
class FolioScreen extends ConsumerStatefulWidget {
  final String folioId;
  const FolioScreen({super.key, required this.folioId});

  @override
  ConsumerState<FolioScreen> createState() => _FolioScreenState();
}

class _FolioScreenState extends ConsumerState<FolioScreen> {
  bool _busy = false;

  String get folioId => widget.folioId;

  @override
  Widget build(BuildContext context) {
    final charges = ref.watch(_chargesProvider(folioId));
    final payments = ref.watch(_paymentsProvider(folioId));
    final folioAsync = ref.watch(_folioProvider(folioId));
    final invoiceAsync = ref.watch(_invoiceProvider(folioId));
    final use24Async = ref.watch(timeFormatProvider);
    final use24 = use24Async.asData?.value ?? false;
    final gstApplicable =
        ref.watch(_propertyProvider).asData?.value.gstApplicable ?? true;
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final shortId = folioId.length > 8 ? folioId.substring(0, 8) : folioId;

    return Scaffold(
      appBar: AppBar(title: Text('Folio $shortId')),
      body: charges.when(
        data: (chargeList) => payments.when(
          data: (payList) {
            final totalCharges = chargeList.fold<double>(
              0,
              (s, c) => s + c.amount,
            );
            final totalTax = InvoiceService.taxFor(
              chargeList,
              gstApplicable: gstApplicable,
            );
            final totalPaid = payList.fold<double>(0, (s, p) => s + p.amount);
            final balance = totalCharges + totalTax - totalPaid;
            final folioRow = folioAsync.asData?.value;
            final closed = folioRow != null && folioRow['status'] == 'closed';
            final invoiceRow = invoiceAsync.asData?.value;
            final invoiceIssued = invoiceRow != null;
            final actionsDisabled = _busy || closed;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                if (closed) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.navy.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          color: AppColors.navy,
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Folio closed — check-out complete',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                // Balance hero card
                Container(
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
                        'BALANCE DUE',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        inr.format(balance),
                        style: TextStyle(
                          color: balance > 0.01
                              ? const Color(0xFFFFCC80)
                              : const Color(0xFFA5D6A7),
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        height: 1,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _FolioMetric(
                            label: 'Total',
                            value: inr.format(totalCharges + totalTax),
                          ),
                          _FolioMetric(
                            label: 'Paid',
                            value: inr.format(totalPaid),
                          ),
                          _FolioMetric(
                            label: 'Balance',
                            value: inr.format(balance),
                            highlight: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Column(
                      children: [
                        _AmountRow(
                          label: 'Charges (excl. GST)',
                          value: inr.format(totalCharges),
                        ),
                        const Divider(height: 18),
                        _AmountRow(
                          label: gstApplicable ? 'GST' : 'GST (not applicable)',
                          value: inr.format(totalTax),
                        ),
                        const Divider(height: 18),
                        _AmountRow(label: 'Paid', value: inr.format(totalPaid)),
                        const Divider(height: 18),
                        _AmountRow(
                          label: 'Balance due',
                          value: inr.format(balance),
                          bold: true,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Charges',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                    Text(
                      '${chargeList.length} item${chargeList.length == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Card(
                  child: chargeList.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              'No charges yet',
                              style: TextStyle(color: AppColors.textMuted),
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < chargeList.length; i++) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  indent: 16,
                                  endIndent: 16,
                                ),
                              _ChargeTile(charge: chargeList[i], inr: inr),
                            ],
                          ],
                        ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Payments',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: payList.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              'No payments recorded yet',
                              style: TextStyle(color: AppColors.textMuted),
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < payList.length; i++) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  indent: 16,
                                  endIndent: 16,
                                ),
                              ListTile(
                                onTap: () => _sharePayment(payList[i]),
                                leading: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: PaymentMethod.color(
                                      payList[i].method,
                                    ).withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    PaymentMethod.icon(payList[i].method),
                                    color: PaymentMethod.color(
                                      payList[i].method,
                                    ),
                                    size: 19,
                                  ),
                                ),
                                title: Text(
                                  'Receipt #${payList[i].receiptNo} — ${PaymentMethod.label(payList[i].method)}',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  TimeFormat.format(
                                    payList[i].paidAt,
                                    use24: use24,
                                  ),
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                trailing: Text(
                                  inr.format(payList[i].amount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.success,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
                const SizedBox(height: 20),
                if (_busy) ...[
                  const LinearProgressIndicator(minHeight: 3),
                  const SizedBox(height: 12),
                ],
                FilledButton.icon(
                  onPressed: actionsDisabled
                      ? null
                      : () => _guarded(_addPayment),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.gold,
                    foregroundColor: AppColors.navy,
                  ),
                  icon: const Icon(Icons.payments_rounded),
                  label: const Text('Take payment'),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: actionsDisabled ? null : () => _guarded(_addExtra),
                  icon: const Icon(Icons.add_shopping_cart_rounded),
                  label: const Text('Add extra'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed:
                      (actionsDisabled ||
                          invoiceIssued ||
                          chargeList.isEmpty ||
                          balance > 0.01)
                      ? null
                      : () => _issueInvoice(chargeList),
                  icon: const Icon(Icons.receipt_long_rounded),
                  label: Text(
                    invoiceIssued
                        ? 'Invoice issued: ${invoiceRow['number']}'
                        : (gstApplicable
                              ? 'Issue GST invoice'
                              : 'Issue invoice'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: actionsDisabled ? null : _checkout,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: BorderSide(
                      color: AppColors.danger.withValues(alpha: 0.4),
                    ),
                  ),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Check out'),
                ),
              ],
            );
          },
          loading: () => const AppLoading(label: 'Loading payments…'),
          error: (e, _) => AppErrorState(message: '$e'),
        ),
        loading: () => const AppLoading(label: 'Loading folio…'),
        error: (e, _) => AppErrorState(message: '$e'),
      ),
    );
  }

  /// Runs [action] with a busy guard (no double-taps / double-posts) and user
  /// feedback on failure, so DB errors never vanish as unhandled async errors.
  Future<void> _guarded(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      _snack('Failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addExtra() async {
    final db = ref.read(dbProvider);
    final extras = await ref.read(extrasProvider.future);
    if (!mounted) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Add extra charge'),
        children: extras
            .map(
              (e) => SimpleDialogOption(
                onPressed: () => Navigator.pop(c, e.id),
                child: Text(
                  '${e.name} — ₹${e.price.toStringAsFixed(0)} (+${e.gstRate}% GST)',
                ),
              ),
            )
            .toList(),
      ),
    );
    if (picked == null || !mounted) return;
    final item = extras.firstWhere((e) => e.id == picked);
    await db.addCharge(
      folioId: folioId,
      type: 'other',
      description: item.name,
      qty: 1,
      amount: item.price,
      sacCode: item.sacCode,
      gstRate: item.gstRate,
    );
    _snack('Extra added: ${item.name}');
  }

  Future<void> _addPayment() async {
    final db = ref.read(dbProvider);
    final controller = TextEditingController();
    String method = 'cash';
    String? dialogError;
    final amount = await showDialog<double>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialogState) => AlertDialog(
          title: const Text('Take payment'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(labelText: 'Amount (₹)'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: method,
                items: PaymentMethod.all
                    .map(
                      (m) => DropdownMenuItem(
                        value: m,
                        child: Text(PaymentMethod.label(m)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setDialogState(() => method = v!),
              ),
              if (dialogError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    dialogError!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final v = double.tryParse(controller.text.trim());
                if (v == null || v <= 0) {
                  setDialogState(
                    () => dialogError = 'Enter an amount greater than 0',
                  );
                } else {
                  Navigator.pop(c, v);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (amount == null || !mounted) return;
    final payment = await db.addPayment(
      folioId: folioId,
      amount: amount,
      method: method,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Receipt #${payment.receiptNo} recorded'),
        action: SnackBarAction(
          label: 'Share receipt',
          onPressed: () => _sharePayment(payment),
        ),
        duration: const Duration(seconds: 10),
      ),
    );
  }

  Future<void> _sharePayment(Payment payment) async {
    try {
      final db = ref.read(dbProvider);
      final property = await db.property();
      final use24 = await ref.read(timeFormatProvider.future);
      final bytes = await ReceiptService().build(
        property: property,
        payment: payment,
        use24: use24,
      );
      if (kIsWeb) {
        await Printing.sharePdf(
          bytes: bytes,
          filename: 'receipt-${payment.receiptNo}.pdf',
        );
      } else {
        await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: 'Receipt #${payment.receiptNo}',
        );
        try {
          await sharePdf(
            bytes,
            'receipt-${payment.receiptNo}.pdf',
            text:
                'Receipt #${payment.receiptNo} — ${PaymentMethod.label(payment.method)}',
          );
        } catch (_) {
          // Sharing is a convenience — the PDF was already printed.
        }
      }
    } catch (e) {
      _snack('Could not share receipt: $e');
    }
  }

  /// Collect the guest's 2-digit state code (needed to pick IGST vs
  /// CGST/SGST) when the guest record has none.
  Future<String?> _promptStateCode() async {
    final controller = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialogState) => AlertDialog(
          title: const Text('Guest state code needed'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This guest has no state code on record. Enter the 2-digit code (e.g. 22) to decide CGST/SGST vs IGST.',
              ),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'State code'),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final t = controller.text.trim();
                if (RegExp(r'^\d{2}$').hasMatch(t)) {
                  Navigator.pop(c, t);
                } else {
                  setDialogState(() => error = 'Enter exactly 2 digits');
                }
              },
              child: const Text('Save & issue'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _issueInvoice(List<Charge> chargeList) async {
    await _guarded(() async {
      final db = ref.read(dbProvider);

      final existing = await db.invoiceForFolio(folioId);
      if (existing != null) {
        ref.invalidate(_invoiceProvider(folioId));
        _snack('Invoice ${existing['number']} already issued for this folio');
        return;
      }

      final property = await db.property();
      final gstApplicable = property.gstApplicable;
      final docLabel = gstApplicable ? 'GST invoice' : 'Invoice';
      final fy = InvoiceService.fyOf(DateTime.now());
      final service = InvoiceService();

      // Fetch everything first; the number is allocated only by the atomic
      // issuance RPC below, so a failure here burns no GST series number and
      // a folio can never get two invoices.
      final folio = await db.client
          .from('folio')
          .select('booking_id, status')
          .eq('id', folioId)
          .single();
      if (folio['status'] == 'closed') {
        _snack('Folio is closed — cannot issue an invoice');
        return;
      }
      final bookingRow = await db.client
          .from('booking')
          .select()
          .eq('id', folio['booking_id'])
          .single();
      final guestRow = await db.client
          .from('guest')
          .select()
          .eq('id', bookingRow['guest_id'])
          .single();

      var stateCode = ((guestRow['state_code'] as String?) ?? '').trim();
      if (gstApplicable && stateCode.isEmpty) {
        if (!mounted) return;
        final entered = await _promptStateCode();
        if (!mounted) return;
        if (entered == null) {
          _snack('Invoice cancelled — guest state code is required for GST');
          return;
        }
        stateCode = entered;
        await db.setGuestStateCode(guestRow['id'] as String, stateCode);
        guestRow['state_code'] = stateCode;
      }
      final intraState = !gstApplicable || stateCode == property.stateCode;

      final totals = service.build(
        number: '',
        fy: fy,
        charges: chargeList,
        intraState: intraState,
        issuedAt: DateTime.now(),
        gstApplicable: gstApplicable,
      );
      final issued = await db.issueInvoice(
        folioId: folioId,
        fy: fy,
        prefix: property.invoicePrefix,
        taxable: totals.taxable,
        cgst: totals.cgst,
        sgst: totals.sgst,
        igst: totals.igst,
        total: totals.total,
      );
      final number = issued['number'] as String;
      ref.invalidate(_invoiceProvider(folioId));

      // PDF (prints the number, so it is built after issuance), upload to the
      // private `invoices` bucket (optional), attach, then offer it for
      // print/share. A PDF failure leaves a valid invoice without a file —
      // it can be regenerated from the stored row.
      final invoice = service.build(
        number: number,
        fy: fy,
        charges: chargeList,
        intraState: intraState,
        issuedAt: DateTime.parse(issued['issued_at'] as String),
        gstApplicable: gstApplicable,
      );
      Uint8List bytes;
      try {
        bytes = await service.buildPdf(
          property: property,
          guest: Guest.fromJson(guestRow),
          booking: Booking.fromJson(bookingRow),
          invoice: invoice,
        );
        try {
          final path = await db.uploadPrivate('invoices', '$number.pdf', bytes);
          await db.attachInvoicePdf(issued['id'] as String, path);
        } catch (_) {
          // Storage is optional — the invoice is still valid without the file.
        }
      } catch (e) {
        _snack('Invoice $number issued, but PDF generation failed: $e');
        return;
      }

      // Offer the PDF: print / download (all platforms) and the native share
      // sheet (WhatsApp, email, …) where available.
      if (kIsWeb) {
        await Printing.sharePdf(bytes: bytes, filename: '$number.pdf');
      } else {
        await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: '$docLabel $number',
        );
        try {
          await sharePdf(
            bytes,
            '$number.pdf',
            text:
                '$docLabel $number — total ₹${invoice.total.toStringAsFixed(2)}',
          );
        } catch (_) {
          // Sharing is a convenience — the PDF was already printed.
        }
      }
      _snack(
        '$docLabel $number issued — total ₹${invoice.total.toStringAsFixed(2)}',
      );
    });
  }

  Future<void> _checkout() async {
    await _guarded(() async {
      final db = ref.read(dbProvider);
      final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
      final charges =
          ref.read(_chargesProvider(folioId)).asData?.value ?? const <Charge>[];
      final payments =
          ref.read(_paymentsProvider(folioId)).asData?.value ??
          const <Payment>[];
      final property = await db.property();
      final balance =
          charges.fold<double>(0, (s, c) => s + c.amount) +
          InvoiceService.taxFor(
            charges,
            gstApplicable: property.gstApplicable,
          ) -
          payments.fold<double>(0, (s, p) => s + p.amount);
      if (balance > 0.01) {
        _snack(
          'Collect the outstanding ${inr.format(balance)} before check-out',
        );
        return;
      }

      final folio = await db.client
          .from('folio')
          .select('booking_id, status')
          .eq('id', folioId)
          .single();
      if (folio['status'] == 'closed') {
        _snack('Folio already closed');
        return;
      }
      if (!mounted) return;
      DateTime actualOut = DateTime.now();
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(builder: (c, setD) => AlertDialog(
          title: const Text('Check out?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Close the folio and check out this guest? The room will be marked for cleaning.'),
            const SizedBox(height: 12),
            ListTile(contentPadding: EdgeInsets.zero, title: const Text('Actual check-out time'), subtitle: Text(DateFormat('d MMM yyyy, hh:mm a').format(actualOut)),
              trailing: TextButton(child: const Text('Change'), onPressed: () async {
                final d = await showDatePicker(context: c, initialDate: actualOut, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 365)));
                if (d == null || !c.mounted) return;
                final t = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(actualOut));
                if (t == null) return;
                setD(() => actualOut = DateTime(d.year,d.month,d.day,t.hour,t.minute));
              })), 
            const Text('Use back date/time if you are entering this later.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Check out')),
          ],
        )),
      );
      if (confirm != true || !mounted) return;

      final bookingId = folio['booking_id'] as String;
      final roomRow = await db.client
          .from('booking')
          .select('room_id')
          .eq('id', bookingId)
          .single();
      await db.setBookingStatus(bookingId, 'checked-out');
      await db.updateBookingStay(bookingId, actualCheckOutAt: actualOut);
      await db.setRoomStatus(roomRow['room_id'] as String, 'cleaning');
      await db.client
          .from('folio')
          .update({
            'status': 'closed',
            'closed_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', folioId);
      if (mounted) context.go('/dashboard/rooms');
    });
  }
}

class _FolioMetric extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _FolioMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Colors.white60,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: highlight ? AppColors.gold : Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;

  const _AmountRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: bold ? AppColors.navy : AppColors.textMuted,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 16 : 14,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
            color: bold ? AppColors.navy : AppColors.navyLight,
          ),
        ),
      ],
    );
  }
}

class _ChargeTile extends StatelessWidget {
  final Charge charge;
  final NumberFormat inr;

  const _ChargeTile({required this.charge, required this.inr});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: AppColors.goldSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          charge.type == 'room'
              ? Icons.bed_outlined
              : Icons.receipt_long_outlined,
          color: AppColors.navy,
          size: 19,
        ),
      ),
      title: Text(
        charge.description,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '${charge.type} · GST ${charge.gstRate}%',
        style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
      ),
      trailing: Text(
        inr.format(charge.amount),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
  }
}

final _chargesProvider = StreamProvider.family(
  (ref, String folioId) => ref.watch(dbProvider).chargesStream(folioId),
);
final _paymentsProvider = StreamProvider.family(
  (ref, String folioId) => ref.watch(dbProvider).paymentsStream(folioId),
);
final _folioProvider = FutureProvider.family((ref, String folioId) async {
  final db = ref.watch(dbProvider);
  return db.client.from('folio').select().eq('id', folioId).maybeSingle();
});
final _invoiceProvider = FutureProvider.family(
  (ref, String folioId) => ref.watch(dbProvider).invoiceForFolio(folioId),
);
final _propertyProvider = FutureProvider.autoDispose<Property>(
  (ref) => ref.watch(dbProvider).property(),
);
