import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/booking.dart';
import 'invoice_service.dart';
import '../models/property.dart';
import '../utils/payment_method.dart';
import '../utils/time_format.dart';

/// Compact payment receipt PDF.
class ReceiptService {
  static final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  Future<Uint8List> build({
    required Property property,
    required Payment payment,
    required bool use24,
  }) async {
    final doc = pw.Document();
    final time = TimeFormat.format(payment.paidAt, use24: use24);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(property.legalName,
                style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
            pw.Text(property.address),
            pw.Text('Phone: ${property.phone}  |  GSTIN: ${property.gstin}'),
            pw.SizedBox(height: 16),
            pw.Text('PAYMENT RECEIPT',
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.Text('Receipt #${payment.receiptNo}',
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 12),
            _row('Date & time', time),
            _row('Payment method', PaymentMethod.label(payment.method)),
            _row('Amount received', _inr.format(payment.amount)),
            pw.Divider(height: 22),
            pw.Text('Amount in words: ${InvoiceService.amountInWords(payment.amount)}'),
            pw.Spacer(),
            pw.Text('Computer generated — gphms. Subject to ${property.stateName} jurisdiction.',
                style: const pw.TextStyle(fontSize: 9)),
          ],
        ),
      ),
    );
    return doc.save();
  }

  static pw.Widget _row(String label, String value) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label),
          pw.Text(value, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ],
      );
}
