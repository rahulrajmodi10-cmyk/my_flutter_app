import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../models/booking.dart';
import '../models/guest.dart';
import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../services/invoice_service.dart';
import '../utils/share_pdf.dart';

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
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final shortId = folioId.length > 8 ? folioId.substring(0, 8) : folioId;

    return Scaffold(
      appBar: AppBar(title: Text('Folio $shortId')),
      body: charges.when(
        data: (chargeList) => payments.when(
          data: (payList) {
            final totalCharges =
                chargeList.fold<double>(0, (s, c) => s + c.amount);
            final totalTax = InvoiceService.taxFor(chargeList);
            final totalPaid = payList.fold<double>(0, (s, p) => s + p.amount);
            final balance = totalCharges + totalTax - totalPaid;
            final folioRow = folioAsync.asData?.value;
            final closed = folioRow != null && folioRow['status'] == 'closed';
            final invoiceRow = invoiceAsync.asData?.value;
            final invoiceIssued = invoiceRow != null;
            final actionsDisabled = _busy || closed;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (closed)
                  const ListTile(
                    leading: Icon(Icons.lock),
                    title: Text('Folio closed — check-out complete'),
                  ),
                _summary('Charges (excl. GST)', inr.format(totalCharges)),
                _summary('GST', inr.format(totalTax)),
                _summary('Paid', inr.format(totalPaid)),
                _summary('Balance due', inr.format(balance), bold: true),
                const Divider(),
                const Text('Charges', style: TextStyle(fontWeight: FontWeight.bold)),
                if (chargeList.isEmpty)
                  const ListTile(
                    dense: true,
                    title: Text('No charges yet'),
                  ),
                ...chargeList.map((c) => ListTile(
                      dense: true,
                      title: Text('${c.description} (${c.type})'),
                      subtitle: Text('GST ${c.gstRate}%'),
                      trailing: Text(inr.format(c.amount)),
                    )),
                const Divider(),
                const Text('Payments', style: TextStyle(fontWeight: FontWeight.bold)),
                ...payList.map((p) => ListTile(
                      dense: true,
                      title: Text('Receipt #${p.receiptNo} — ${p.method}'),
                      trailing: Text(inr.format(p.amount)),
                    )),
                const SizedBox(height: 16),
                if (_busy) const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  ElevatedButton.icon(
                    onPressed: actionsDisabled ? null : () => _guarded(_addExtra),
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('Add extra'),
                  ),
                  ElevatedButton.icon(
                    onPressed: actionsDisabled ? null : () => _guarded(_addPayment),
                    icon: const Icon(Icons.payments),
                    label: const Text('Take payment'),
                  ),
                  ElevatedButton.icon(
                    onPressed: (actionsDisabled ||
                            invoiceIssued ||
                            chargeList.isEmpty ||
                            balance > 0.01)
                        ? null
                        : () => _issueInvoice(chargeList),
                    icon: const Icon(Icons.receipt_long),
                    label: Text(invoiceIssued
                        ? 'Invoice issued: ${invoiceRow['number']}'
                        : 'Issue GST invoice'),
                  ),
                  OutlinedButton.icon(
                    onPressed: actionsDisabled ? null : _checkout,
                    icon: const Icon(Icons.logout),
                    label: const Text('Check out'),
                  ),
                ]),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Error: $e')),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }

  Widget _summary(String label, String value, {bool bold = false}) => ListTile(
        dense: true,
        title: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
        trailing: Text(value, style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
      );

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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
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
            .map((e) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, e.id),
                  child: Text('${e.name} — ₹${e.price.toStringAsFixed(0)} (+${e.gstRate}% GST)'),
                ))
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
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: 'Amount (₹)'),
              keyboardType: TextInputType.number,
            ),
            DropdownButton<String>(
              value: method,
              items: const ['cash', 'card', 'upi', 'bank']
                  .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                  .toList(),
              onChanged: (v) => setDialogState(() => method = v!),
            ),
            if (dialogError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(dialogError!,
                    style: const TextStyle(color: Colors.red)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final v = double.tryParse(controller.text.trim());
                if (v == null || v <= 0) {
                  setDialogState(
                      () => dialogError = 'Enter an amount greater than 0');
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
    await db.addPayment(folioId: folioId, amount: amount, method: method);
    _snack('Payment recorded');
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
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
                'This guest has no state code on record. Enter the 2-digit code (e.g. 22) to decide CGST/SGST vs IGST.'),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'State code'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!,
                    style: const TextStyle(color: Colors.red)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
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
      if (stateCode.isEmpty) {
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
      final intraState = stateCode == property.stateCode;

      final totals = service.build(
        number: '',
        fy: fy,
        charges: chargeList,
        intraState: intraState,
        issuedAt: DateTime.now(),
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
          name: 'GST invoice $number',
        );
        try {
          await sharePdf(
            bytes,
            '$number.pdf',
            text: 'GST invoice $number — total ₹${invoice.total.toStringAsFixed(2)}',
          );
        } catch (_) {
          // Sharing is a convenience — the PDF was already printed.
        }
      }
      _snack('GST invoice $number issued — total ₹${invoice.total.toStringAsFixed(2)}');
    });
  }

  Future<void> _checkout() async {
    await _guarded(() async {
      final db = ref.read(dbProvider);
      final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
      final charges =
          ref.read(_chargesProvider(folioId)).asData?.value ?? const <Charge>[];
      final payments =
          ref.read(_paymentsProvider(folioId)).asData?.value ?? const <Payment>[];
      final balance = charges.fold<double>(0, (s, c) => s + c.amount) +
          InvoiceService.taxFor(charges) -
          payments.fold<double>(0, (s, p) => s + p.amount);
      if (balance > 0.01) {
        _snack('Collect the outstanding ${inr.format(balance)} before check-out');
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
      final confirm = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Check out?'),
          content: const Text(
              'Close the folio and check out this guest? The room will be marked for cleaning.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Check out')),
          ],
        ),
      );
      if (confirm != true || !mounted) return;

      final bookingId = folio['booking_id'] as String;
      final roomRow = await db.client
          .from('booking')
          .select('room_id')
          .eq('id', bookingId)
          .single();
      await db.setBookingStatus(bookingId, 'checked-out');
      await db.setRoomStatus(roomRow['room_id'] as String, 'cleaning');
      await db.client.from('folio').update({
        'status': 'closed',
        'closed_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', folioId);
      if (mounted) context.go('/rooms');
    });
  }
}

final _chargesProvider =
    StreamProvider.family((ref, String folioId) => ref.watch(dbProvider).chargesStream(folioId));
final _paymentsProvider =
    StreamProvider.family((ref, String folioId) => ref.watch(dbProvider).paymentsStream(folioId));
final _folioProvider = FutureProvider.family((ref, String folioId) async {
  final db = ref.watch(dbProvider);
  return db.client.from('folio').select().eq('id', folioId).maybeSingle();
});
final _invoiceProvider = FutureProvider.family(
    (ref, String folioId) => ref.watch(dbProvider).invoiceForFolio(folioId));
