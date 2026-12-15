import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/booking.dart';
import '../models/guest.dart';
import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';
import '../services/invoice_service.dart';

/// Folio for one stay: charges (room + extras), payments, GST invoice.
class FolioScreen extends ConsumerWidget {
  final String folioId;
  const FolioScreen({super.key, required this.folioId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final charges = ref.watch(_chargesProvider(folioId));
    final payments = ref.watch(_paymentsProvider(folioId));
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    return Scaffold(
      appBar: AppBar(title: Text('Folio ${folioId.substring(0, 8)}')),
      body: charges.when(
        data: (chargeList) => payments.when(
          data: (payList) {
            final totalCharges = chargeList.fold<double>(0, (s, c) => s + c.amount);
            final totalPaid = payList.fold<double>(0, (s, p) => s + p.amount);
            final balance = totalCharges - totalPaid;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _summary('Charges', inr.format(totalCharges)),
                _summary('Paid', inr.format(totalPaid)),
                _summary('Balance', inr.format(balance), bold: true),
                const Divider(),
                const Text('Charges', style: TextStyle(fontWeight: FontWeight.bold)),
                ...chargeList.map((c) => ListTile(
                      dense: true,
                      title: Text('${c.description} (${c.type})'),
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
                Wrap(spacing: 8, children: [
                  ElevatedButton.icon(
                    onPressed: () => _addExtra(context, ref),
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('Add extra'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _addPayment(context, ref),
                    icon: const Icon(Icons.payments),
                    label: const Text('Take payment'),
                  ),
                  ElevatedButton.icon(
                    onPressed: balance <= 0.01
                        ? () => _issueInvoice(context, ref, chargeList)
                        : null,
                    icon: const Icon(Icons.receipt_long),
                    label: const Text('Issue GST invoice'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _checkOut(context, ref),
                    icon: const Icon(Icons.logout),
                    label: const Text('Check out'),
                  ),
                ]),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Text('Error: $e'),
      ),
    );
  }

  Widget _summary(String label, String value, {bool bold = false}) => ListTile(
        dense: true,
        title: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
        trailing: Text(value, style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
      );

  Future<void> _addExtra(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final extras = await ref.read(extrasProvider.future);
    if (!context.mounted) return;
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
    if (picked == null) return;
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
  }

  Future<void> _addPayment(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final controller = TextEditingController();
    String method = 'cash';
    final amount = await showDialog<double>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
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
              onChanged: (v) => setState(() => method = v!),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final v = double.tryParse(controller.text);
                if (v != null && v > 0) Navigator.pop(c, v);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (amount == null) return;
    await db.addPayment(folioId: folioId, amount: amount, method: method);
  }

  Future<void> _issueInvoice(
      BuildContext context, WidgetRef ref, List<dynamic> chargeList) async {
    final db = ref.read(dbProvider);
    final property = await db.property();
    final fy = InvoiceService.fyOf(DateTime.now());
    final number = await db.nextInvoiceNumber(fy, property.invoicePrefix);
    // guest state vs property state decides CGST/SGST vs IGST
    final folio = await db.client.from('folio').select('booking_id').eq('id', folioId).single();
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
    final intraState = (guestRow['state_code'] ?? property.stateCode) == property.stateCode;

    final charges = chargeList.map((c) => c as dynamic).toList();
    final invoice = InvoiceService().build(
      number: number,
      fy: fy,
      charges: charges.cast(),
      intraState: intraState,
    );
    await db.saveInvoice(
      folioId: folioId,
      number: number,
      fy: fy,
      taxable: invoice.taxable,
      cgst: invoice.cgst,
      sgst: invoice.sgst,
      igst: invoice.igst,
      total: invoice.total,
    );

    // Generate the PDF and share it (WhatsApp/email/print via the share sheet).
    final bytes = await InvoiceService().buildPdf(
      property: property,
      guest: Guest.fromJson(guestRow),
      booking: Booking.fromJson(bookingRow),
      invoice: invoice,
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$number.pdf');
    await file.writeAsBytes(bytes);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path)],
      subject: 'GST invoice $number',
      text: 'GST invoice $number — total ₹${invoice.total.toStringAsFixed(2)}',
    ));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('GST invoice $number issued — total ₹${invoice.total.toStringAsFixed(2)}')),
      );
    }
  }

  Future<void> _checkOut(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final folio = await db.client.from('folio').select().eq('id', folioId).single();
    await db.setBookingStatus(folio['booking_id'] as String, 'checked-out');
    final roomRow = await db.client
        .from('booking')
        .select('room_id')
        .eq('id', folio['booking_id'])
        .single();
    await db.setRoomStatus(roomRow['room_id'] as String, 'cleaning');
    await db.client
        .from('folio')
        .update({'status': 'closed', 'closed_at': DateTime.now().toIso8601String()})
        .eq('id', folioId);
    if (context.mounted) context.go('/rooms');
  }
}

final _chargesProvider =
    StreamProvider.family((ref, String folioId) => ref.watch(dbProvider).chargesStream(folioId));
final _paymentsProvider =
    StreamProvider.family((ref, String folioId) => ref.watch(dbProvider).paymentsStream(folioId));
