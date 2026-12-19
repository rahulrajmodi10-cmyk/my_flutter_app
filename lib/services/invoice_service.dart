import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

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
    required DateTime issuedAt,
    required List<Charge> charges,
    required bool intraState,
  }) {
    if (charges.isEmpty) {
      throw ArgumentError('Cannot build a GST invoice with no charges');
    }
    // Group by (sac, rate) first and round tax once per group, so the printed
    // line tax always equals the group's taxable x rate.
    final groups = <String, InvoiceLine>{};
    for (final c in charges) {
      final key = '${c.sacCode}|${c.gstRate}';
      final existing = groups[key];
      groups[key] = InvoiceLine(
        description: existing == null
            ? '${c.description} (SAC ${c.sacCode})'
            : '${existing.description} + ${c.description}',
        sacCode: c.sacCode,
        gstRate: c.gstRate,
        taxable: (existing?.taxable ?? 0) + c.amount,
        tax: 0,
      );
    }
    final lines = groups.values
        .map((l) => InvoiceLine(
              description: l.description,
              sacCode: l.sacCode,
              gstRate: l.gstRate,
              taxable: l.taxable,
              tax: _roundHalfUp(l.taxable * l.gstRate / 100),
            ))
        .toList();
    final taxable = _roundHalfUp(lines.fold<double>(0, (s, l) => s + l.taxable));
    final tax = _roundHalfUp(lines.fold<double>(0, (s, l) => s + l.tax));
    // CGST + SGST must sum to the tax total exactly: round CGST, derive SGST.
    final cgst = intraState ? _roundHalfUp(tax / 2) : 0.0;
    final sgst = intraState ? _roundHalfUp(tax - cgst) : 0.0;
    final igst = intraState ? 0.0 : tax;
    return GstInvoice(
      number: number,
      fy: fy,
      issuedAt: issuedAt,
      taxable: taxable,
      cgst: cgst,
      sgst: sgst,
      igst: igst,
      total: _roundHalfUp(taxable + cgst + sgst + igst),
      lines: lines,
    );
  }

  /// Total GST on [charges], computed exactly as [build] does (per-group
  /// rounding). Used for the folio balance so it matches the invoice total.
  static double taxFor(List<Charge> charges) {
    if (charges.isEmpty) return 0;
    final inv = InvoiceService().build(
      number: '',
      fy: '',
      issuedAt: DateTime(2000),
      charges: charges,
      intraState: true,
    );
    return inv.cgst + inv.sgst;
  }

  static double _roundHalfUp(double v) => (v * 100).round() / 100;

  /// Indian financial year for a date: Apr–Mar, e.g. '2026-27'.
  static String fyOf(DateTime d) {
    final y = d.month >= 4 ? d.year : d.year - 1;
    return '$y-${(y + 1).toString().substring(2)}';
  }

  /// Indian-system number to words, e.g. 123456.50 ->
  /// "One lakh twenty-three thousand four hundred fifty-six rupees and fifty paise only".
  static String amountInWords(double amount) {
    final totalPaise = (amount * 100).round();
    if (totalPaise == 0) return 'Zero rupees only';
    final rupees = totalPaise ~/ 100;
    final paise = totalPaise % 100;
    final rupeesWords = rupees == 0 ? 'Zero' : _inWords(rupees);
    final text = StringBuffer(
        '$rupeesWords ${rupees == 1 ? 'rupee' : 'rupees'}');
    if (paise > 0) text.write(' and ${_inWords(paise)} paise');
    text.write(' only');
    final s = text.toString();
    return s[0].toUpperCase() + s.substring(1);
  }

  static String _inWords(int n) {
    const ones = [
      '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight',
      'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen',
      'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen',
    ];
    const tens = [
      '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy',
      'Eighty', 'Ninety',
    ];
    String twoDigits(int x) {
      if (x < 20) return ones[x];
      final t = tens[x ~/ 10];
      return x % 10 == 0 ? t : '$t-${ones[x % 10]}';
    }

    String segment(String value, String rest) =>
        rest.isEmpty ? value : '$value $rest';
    if (n < 100) return twoDigits(n);
    if (n < 1000) {
      return segment('${ones[n ~/ 100]} hundred', n % 100 == 0 ? '' : _inWords(n % 100));
    }
    if (n < 100000) {
      return segment('${_inWords(n ~/ 1000)} thousand', n % 1000 == 0 ? '' : _inWords(n % 1000));
    }
    if (n < 10000000) {
      return segment('${_inWords(n ~/ 100000)} lakh', n % 100000 == 0 ? '' : _inWords(n % 100000));
    }
    return segment('${_inWords(n ~/ 10000000)} crore', n % 10000000 == 0 ? '' : _inWords(n % 10000000));
  }

  /// GST rate without false precision: 12 -> '12', 12.5 -> '12.5', 12.50 -> '12.5'.
  static String _formatRate(double rate) {
    if (rate == rate.roundToDouble()) return rate.toStringAsFixed(0);
    return rate.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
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
            pw.Text('Date: ${DateFormat('dd-MM-yyyy').format(invoice.issuedAt)}  FY: ${invoice.fy}'),
            pw.SizedBox(height: 8),
            pw.Text('Bill to: ${guest.name}'),
            pw.Text('Phone: ${guest.phone}${guest.gstin != null ? '  |  GSTIN: ${guest.gstin}' : ''}'),
            if (guest.address != null && guest.address!.isNotEmpty)
              pw.Text('Address: ${guest.address}'),
            pw.Text('Place of supply: ${guest.stateCode ?? '—'}'),
            if (guest.idType != null)
              pw.Text('ID: ${guest.idType!.toUpperCase()} ${guest.idNumberMasked ?? ''}'),
            pw.Text(
                'Stay: ${DateFormat('dd-MM-yyyy').format(booking.checkIn)} → ${DateFormat('dd-MM-yyyy').format(booking.checkOut)} (${booking.nights} nights)'),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headers: ['Description', 'SAC', 'Taxable', 'GST %', 'Tax'],
              data: invoice.lines
                  .map((l) => [
                        l.description,
                        l.sacCode,
                        _inr.format(l.taxable),
                        _formatRate(l.gstRate),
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
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: invoice.number,
                width: 80,
                height: 80,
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
