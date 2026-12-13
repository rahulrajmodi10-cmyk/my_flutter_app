import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/widgets.dart';

import '../models/booking.dart';
import '../models/guest.dart';
import '../models/invoice.dart';
import '../models/property.dart';

/// GST calculation + PDF invoice generation.
///
/// Intra-state (guest state == property state): CGST + SGST (rate/2 each).
/// Inter-state: IGST (full rate). Tax is rounded per line, half-up.
class InvoiceService {
  static final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

  /// Build invoice lines from folio charges. `intraState` decides CGST/SGST vs IGST.
  GstInvoice build({
    required String number,
    required String fy,
    required List<Charge> charges,
    required bool intraState,
  }) {
    // Group by (sac, rate) so the invoice shows clean tax breakup lines.
    final groups = <String, InvoiceLine>{};
    double taxable = 0, tax = 0;
    for (final c in charges) {
      final key = '${c.sacCode}|${c.gstRate}';
      final lineTax = _roundHalfUp(c.amount * c.gstRate / 100);
      taxable += c.amount;
      tax += lineTax;
      final existing = groups[key];
      groups[key] = InvoiceLine(
        description: existing == null
            ? '${c.description} (SAC ${c.sacCode})'
            : '${existing.description} + ${c.description}',
        sacCode: c.sacCode,
        gstRate: c.gstRate,
        taxable: (existing?.taxable ?? 0) + c.amount,
        tax: (existing?.tax ?? 0) + lineTax,
      );
    }
    final lines = groups.values.toList();
    return GstInvoice(
      number: number,
      fy: fy,
      taxable: taxable,
      cgst: intraState ? _roundHalfUp(tax / 2) : 0,
      sgst: intraState ? _roundHalfUp(tax / 2) : 0,
      igst: intraState ? 0 : _roundHalfUp(tax),
      total: taxable + tax,
      lines: lines,
    );
  }

  static double _roundHalfUp(double v) => (v * 100).round() / 100;

  /// Indian financial year for a date: Apr–Mar, e.g. '2026-27'.
  static String fyOf(DateTime d) {
    final y = d.month >= 4 ? d.year : d.year - 1;
    return '$y-${(y + 1).toString().substring(2)}';
  }

  static String amountInWords(double amount) {
    // Simple formatting; for legal invoices use a full num-to-words package.
    return '${amount.toStringAsFixed(2)} only';
  }

  /// Render a GST invoice PDF (bytes). Includes seller/buyer GSTIN, SAC,
  /// tax breakup, amount in words and a QR of the invoice number.
  Future<Uint8List> buildPdf({
    required Property property,
    required Guest guest,
    required Booking booking,
    required GstInvoice invoice,
  }) async {
    final doc = pw.Document();
    final qrPainter = QrPainter(
      data: invoice.number,
      version: QrVersions.auto,
      gapless: true,
    );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(property.legalName,
                style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
            pw.Text(property.address),
            pw.Text('GSTIN: ${property.gstin}  |  State: ${property.stateName} (${property.stateCode})'),
            pw.SizedBox(height: 8),
            pw.Text('TAX INVOICE ${invoice.number}',
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.Text('Date: ${DateFormat('dd-MM-yyyy').format(DateTime.now())}  FY: ${invoice.fy}'),
            pw.SizedBox(height: 8),
            pw.Text('Bill to: ${guest.name}'),
            pw.Text('Phone: ${guest.phone}${guest.gstin != null ? '  |  GSTIN: ${guest.gstin}' : ''}'),
            if (guest.idType != null)
              pw.Text('ID: ${guest.idType!.toUpperCase()} ${guest.idNumberMasked ?? ''}'),
            pw.Text(
                'Stay: ${DateFormat('dd-MM-yyyy').format(booking.checkIn)} → ${DateFormat('dd-MM-yyyy').format(booking.checkOut)} (${booking.nights} nights)'),
            pw.SizedBox(height: 12),
            pw.Table.fromTextArray(
              headers: ['Description', 'SAC', 'Taxable', 'GST %', 'Tax'],
              data: invoice.lines
                  .map((l) => [
                        l.description,
                        l.sacCode,
                        _inr.format(l.taxable),
                        l.gstRate.toStringAsFixed(0),
                        _inr.format(l.tax),
                      ])
                  .toList(),
            ),
            pw.SizedBox(height: 8),
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('Taxable value: ${_inr.format(invoice.taxable)}'),
                if (invoice.cgst > 0) ...[
                  pw.Text('CGST: ${_inr.format(invoice.cgst)}'),
                  pw.Text('SGST: ${_inr.format(invoice.sgst)}'),
                ],
                if (invoice.igst > 0) pw.Text('IGST: ${_inr.format(invoice.igst)}'),
                pw.Text('Total: ${_inr.format(invoice.total)}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                pw.Text('Amount in words: ${amountInWords(invoice.total)}'),
              ]),
              pw.Container(
                width: 80,
                height: 80,
                child: pw.CustomPaint(
                  painter: _QrPdfPainter(qrPainter),
                ),
              ),
            ]),
            pw.Spacer(),
            pw.Text('Computer generated — gphms. Subject to ${property.stateName} jurisdiction.'),
          ],
        ),
      ),
    );
    return doc.save();
  }
}

/// Paints a qr_flutter QrPainter into a PDF page.
class _QrPdfPainter extends PdfPainter {
  final QrPainter qr;
  _QrPdfPainter(this.qr);

  @override
  void paint(Canvas canvas, Size size) {
    // qr_flutter draws on Flutter's Canvas; for PDF we re-draw via qr's
    // paint on a picture recorder is not available — simplest correct path:
    // draw modules manually.
    final qrcode = qr.qrcode;
    final moduleCount = qrcode.moduleCount;
    final moduleSize = size.width / moduleCount;
    for (var x = 0; x < moduleCount; x++) {
      for (var y = 0; y < moduleCount; y++) {
        if (qrcode.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(x * moduleSize, y * moduleSize, moduleSize, moduleSize),
            PdfBrush()..color = PdfColors.black,
          );
        }
      }
    }
  }
}
