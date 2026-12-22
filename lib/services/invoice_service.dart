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
    required List<Charge> charges,
    required bool intraState,
    DateTime? issuedAt,
    bool gstApplicable = true,
  }) {
    if (charges.isEmpty) {
      throw ArgumentError('Cannot build a GST invoice with no charges');
    }
    // Group by (sac, rate) first and round tax once per group, so the printed
    // line tax always equals the group's taxable x rate (per-charge rounding
    // made grouped lines disagree by a paise).
    final groups = <String, InvoiceLine>{};
    for (final c in charges) {
      // When GST is switched off at the property level, issue a non-GST
      // invoice: charges stay taxable, but every rate and tax line is zero.
      final rate = gstApplicable ? c.gstRate : 0.0;
      final key = '${c.sacCode}|$rate';
      final existing = groups[key];
      groups[key] = InvoiceLine(
        description: existing == null
            ? '${c.description} (SAC ${c.sacCode})'
            : '${existing.description} + ${c.description}',
        sacCode: c.sacCode,
        gstRate: rate,
        taxable: (existing?.taxable ?? 0) + c.amount,
        tax: 0,
      );
    }
    final lines = groups.values
        .map(
          (l) => InvoiceLine(
            description: l.description,
            sacCode: l.sacCode,
            gstRate: l.gstRate,
            taxable: l.taxable,
            tax: gstApplicable ? _roundHalfUp(l.taxable * l.gstRate / 100) : 0,
          ),
        )
        .toList();
    final taxable = _roundHalfUp(
      lines.fold<double>(0, (s, l) => s + l.taxable),
    );
    final tax = _roundHalfUp(lines.fold<double>(0, (s, l) => s + l.tax));
    // CGST + SGST must sum to the tax total exactly: round CGST, derive SGST
    // (rounding both halves independently could drift a paise from the total).
    final cgst = intraState ? _roundHalfUp(tax / 2) : 0.0;
    final sgst = intraState ? _roundHalfUp(tax - cgst) : 0.0;
    final igst = intraState ? 0.0 : tax;
    return GstInvoice(
      number: number,
      fy: fy,
      issuedAt: issuedAt ?? DateTime.now(),
      taxable: taxable,
      cgst: cgst,
      sgst: sgst,
      igst: igst,
      total: _roundHalfUp(taxable + cgst + sgst + igst),
      lines: lines,
    );
  }

  /// Total GST on [charges], computed exactly as [build] does (per-group
  /// rounding). Used for folio/report balances so they match invoice totals.
  static double taxFor(List<Charge> charges, {bool gstApplicable = true}) {
    if (charges.isEmpty || !gstApplicable) return 0;
    final inv = InvoiceService().build(
      number: '',
      fy: '',
      charges: charges,
      intraState: true,
      issuedAt: DateTime(2000),
      gstApplicable: gstApplicable,
    );
    return inv.cgst + inv.sgst;
  }

  static double _roundHalfUp(double v) => (v * 100).round() / 100;

  /// GST rate without false precision: 12 -> '12', 12.5 -> '12.5'.
  static String _formatRate(double rate) {
    if (rate == rate.roundToDouble()) return rate.toStringAsFixed(0);
    return rate
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'0+$'), '')
        .replaceAll(RegExp(r'\.$'), '');
  }

  /// Indian financial year for a date: Apr–Mar, e.g. '2026-27'.
  static String fyOf(DateTime d) {
    final y = d.month >= 4 ? d.year : d.year - 1;
    return '$y-${(y + 1).toString().substring(2)}';
  }

  /// Amount in words, Indian numbering system (lakh / crore), as required on
  /// a GST invoice. E.g. 1234.50 -> "One Thousand Two Hundred Thirty Four
  /// Rupees and Fifty Paise Only".
  static String amountInWords(double amount) {
    final negative = amount < 0;
    final abs = amount.abs();

    var rupees = abs.floor();
    var paise = ((abs - rupees) * 100).round();
    // Rounding can push the paise over 99 (e.g. 10.999 -> 100 paise).
    if (paise >= 100) {
      rupees += 1;
      paise -= 100;
    }

    if (rupees == 0 && paise == 0) {
      return negative ? 'Minus Zero Rupees Only' : 'Zero Rupees Only';
    }

    final parts = <String>[];
    if (rupees > 0) {
      parts.add(
        '${_rupeesInWords(rupees)} ${rupees == 1 ? 'Rupee' : 'Rupees'}',
      );
    }
    if (paise > 0) {
      parts.add('${_underHundred(paise)} ${paise == 1 ? 'Paise' : 'Paise'}');
    }

    final result = '${parts.join(' and ')} Only';
    return negative ? 'Minus $result' : result;
  }

  static const _ones = [
    '',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];

  static const _tens = [
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety',
  ];

  /// 0..99
  static String _underHundred(int n) {
    if (n < 20) return _ones[n];
    final t = _tens[n ~/ 10];
    final o = _ones[n % 10];
    return o.isEmpty ? t : '$t $o';
  }

  /// 0..999
  static String _underThousand(int n) {
    final hundreds = n ~/ 100;
    final rest = n % 100;
    final parts = <String>[];
    if (hundreds > 0) parts.add('${_underHundred(hundreds)} Hundred');
    if (rest > 0) parts.add(_underHundred(rest));
    return parts.join(' ');
  }

  /// A small count (the crore / lakh / thousand multiplier) as words.
  static String _count(int n) {
    if (n < 20) return _ones[n];
    if (n < 100) return _underHundred(n);
    if (n < 1000) return _underThousand(n);
    // Beyond a thousand crores — fall back to digits (never seen on a hotel
    // invoice, but the code must not crash).
    return n.toString();
  }

  /// Indian grouping: crore, lakh, thousand, hundred.
  static String _rupeesInWords(int n) {
    if (n == 0) return 'Zero';

    final crore = n ~/ 10000000;
    final lakh = (n % 10000000) ~/ 100000;
    final thousand = (n % 100000) ~/ 1000;
    final hundred = n % 1000;

    final parts = <String>[];
    if (crore > 0) parts.add('${_count(crore)} Crore');
    if (lakh > 0) parts.add('${_count(lakh)} Lakh');
    if (thousand > 0) parts.add('${_count(thousand)} Thousand');
    if (hundred > 0) parts.add(_underThousand(hundred));
    return parts.join(' ');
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
            pw.Text(
              property.legalName,
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(property.address),
            pw.Text(
              'GSTIN: ${property.gstin}  |  State: ${property.stateName} (${property.stateCode})',
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              '${property.gstApplicable ? 'TAX INVOICE' : 'INVOICE'} ${invoice.number}',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(
              'Date: ${DateFormat('dd-MM-yyyy').format(invoice.issuedAt)}  FY: ${invoice.fy}',
            ),
            pw.SizedBox(height: 8),
            pw.Text('Bill to: ${guest.name}'),
            pw.Text(
              'Phone: ${guest.phone}${guest.gstin != null ? '  |  GSTIN: ${guest.gstin}' : ''}',
            ),
            if (guest.address != null && guest.address!.isNotEmpty)
              pw.Text('Address: ${guest.address}'),
            pw.Text('Place of supply: ${guest.stateCode ?? '—'}'),
            if (guest.idType != null)
              pw.Text(
                'ID: ${guest.idType!.toUpperCase()} ${guest.idNumberMasked ?? ''}',
              ),
            pw.Text(
              'Stay: ${DateFormat('dd-MM-yyyy').format(booking.checkIn)} → ${DateFormat('dd-MM-yyyy').format(booking.checkOut)} (${booking.nights} nights)',
            ),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headers: ['Description', 'SAC', 'Taxable', 'GST %', 'Tax'],
              data: invoice.lines
                  .map(
                    (l) => [
                      l.description,
                      l.sacCode,
                      _inr.format(l.taxable),
                      _formatRate(l.gstRate),
                      _inr.format(l.tax),
                    ],
                  )
                  .toList(),
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Taxable value: ${_inr.format(invoice.taxable)}'),
                    if (!property.gstApplicable) pw.Text('GST: Not applicable'),
                    if (invoice.cgst > 0) ...[
                      pw.Text('CGST: ${_inr.format(invoice.cgst)}'),
                      pw.Text('SGST: ${_inr.format(invoice.sgst)}'),
                    ],
                    if (invoice.igst > 0)
                      pw.Text('IGST: ${_inr.format(invoice.igst)}'),
                    pw.Text(
                      'Total: ${_inr.format(invoice.total)}',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                    ),
                    pw.Text('Amount in words: ${amountInWords(invoice.total)}'),
                  ],
                ),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: invoice.number,
                  width: 80,
                  height: 80,
                ),
              ],
            ),
            pw.Spacer(),
            pw.Text(
              'Computer generated — gphms. Subject to ${property.stateName} jurisdiction.',
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }
}
