import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/day_book.dart';
import '../models/property.dart';
import '../utils/payment_method.dart';
import '../utils/time_format.dart';

/// Printable / shareable daily closing report generated from the Day Book.
class DayBookReportService {
  static final _inr = NumberFormat.currency(locale: 'en_IN', symbol: 'Rs ');

  Future<Uint8List> build({
    required Property property,
    required DayBookData data,
    required bool use24,
  }) async {
    final doc = pw.Document();
    final dateLabel = DateFormat('EEEE, d MMMM yyyy').format(data.date);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Text(
            property.legalName,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 2),
          pw.Text(property.address, style: const pw.TextStyle(fontSize: 9)),
          pw.Text(
            'Phone: ${property.phone}  |  GSTIN: ${property.gstin}',
            style: const pw.TextStyle(fontSize: 9),
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'DAY BOOK - DAILY CLOSING REPORT',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(dateLabel, style: const pw.TextStyle(fontSize: 11)),
          pw.SizedBox(height: 4),
          pw.Text(
            'Opening: ${TimeFormat.format(data.openingAt ?? DateTime(data.date.year, data.date.month, data.date.day), use24: use24)}'
            '    →    Closing: ${TimeFormat.format(data.closingAt ?? DateTime(data.date.year, data.date.month, data.date.day).add(const Duration(days: 1)), use24: use24)}',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          if (data.firstActivity != null)
            pw.Text(
              'First entry: ${TimeFormat.format(data.firstActivity!, use24: use24)}'
              '    |    Last entry: ${TimeFormat.format(data.lastActivity!, use24: use24)}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          pw.SizedBox(height: 4),
          pw.Text(
            data.reconciled
                ? 'Auto-reconciled: all checks passed.'
                : 'Auto-reconciliation raised ${data.issues.length} issue(s): ${data.issues.join('; ')}',
            style: pw.TextStyle(
              fontSize: 9,
              color: data.reconciled ? PdfColors.green700 : PdfColors.orange700,
            ),
          ),
          pw.SizedBox(height: 12),
          _section('Closing summary', [
            _row('Total collection', _money(data.totals.collectionTotal)),
            _row('Total expenses', _money(data.totals.expenseTotal)),
            _row('Net for the day', _money(data.totals.net)),
            _row(
              'Cash movement (cash in - cash out)',
              _money(data.totals.cashMovement),
            ),
          ]),
          pw.SizedBox(height: 10),
          _section('By payment mode', [
            pw.TableHelper.fromTextArray(
              headers: const ['Mode', 'Collection', 'Expense', 'Net'],
              data: [
                for (final m in PaymentMethod.all)
                  [
                    PaymentMethod.label(m),
                    _money(data.totals.collectionFor(m)),
                    _money(data.totals.expenseFor(m)),
                    _money(data.totals.netFor(m)),
                  ],
                [
                  'Total',
                  _money(data.totals.collectionTotal),
                  _money(data.totals.expenseTotal),
                  _money(data.totals.net),
                ],
              ],
              border: pw.TableBorder.all(color: PdfColors.grey300),
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellAlignments: const {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerRight,
                2: pw.Alignment.centerRight,
                3: pw.Alignment.centerRight,
              },
            ),
          ]),
          pw.SizedBox(height: 10),
          _cashHandoverSection(data),
          pw.SizedBox(height: 10),
          _section('Operations', [
            _row('Arrivals', '${data.arrivals}'),
            _row('Departures', '${data.departures}'),
            _row('In-house guests', '${data.inHouse}'),
            _row(
              'Billed to folios',
              '${data.chargesPosted} (${_money(data.chargesAmount)})',
            ),
            _row('Receipts recorded', '${data.receipts.length}'),
            _row('Expenses recorded', '${data.expenseEntries.length}'),
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: pw.Text(
                'Billed to folios = room nights and extras added to guest '
                'bills, not cash received. Cash collected is under Receipts.',
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColors.grey700,
                ),
              ),
            ),
          ]),
          pw.SizedBox(height: 12),
          _section(
            'Receipts (${data.receipts.length})',
            data.receipts.isEmpty
                ? [
                    pw.Text(
                      'No receipts recorded.',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ]
                : [
                    pw.TableHelper.fromTextArray(
                      headers: const [
                        'Time',
                        'Receipt',
                        'Guest / room',
                        'Mode',
                        'Amount',
                      ],
                      data: [
                        for (final e in data.receipts.take(60))
                          [
                            TimeFormat.time(e.at, use24: use24),
                            e.reference,
                            e.subtitle,
                            e.methodLabel,
                            _money(e.amount),
                          ],
                      ],
                      border: pw.TableBorder.all(color: PdfColors.grey300),
                      headerStyle: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                      ),
                      cellStyle: const pw.TextStyle(fontSize: 9),
                      cellAlignments: const {4: pw.Alignment.centerRight},
                    ),
                    if (data.receipts.length > 60)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 4),
                        child: pw.Text(
                          'Showing first 60 of ${data.receipts.length} receipts.',
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ),
                  ],
          ),
          pw.SizedBox(height: 10),
          _section(
            'Expenses (${data.expenseEntries.length})',
            data.expenseEntries.isEmpty
                ? [
                    pw.Text(
                      'No expenses recorded.',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ]
                : [
                    pw.TableHelper.fromTextArray(
                      headers: const ['Time', 'Details', 'Mode', 'Amount'],
                      data: [
                        for (final e in data.expenseEntries.take(60))
                          [
                            TimeFormat.time(e.at, use24: use24),
                            '${e.title} / ${e.subtitle}',
                            e.methodLabel,
                            _money(e.amount),
                          ],
                      ],
                      border: pw.TableBorder.all(color: PdfColors.grey300),
                      headerStyle: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                      ),
                      cellStyle: const pw.TextStyle(fontSize: 9),
                      cellAlignments: const {3: pw.Alignment.centerRight},
                    ),
                    if (data.expenseEntries.length > 60)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 4),
                        child: pw.Text(
                          'Showing first 60 of ${data.expenseEntries.length} expenses.',
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ),
                  ],
          ),
          pw.SizedBox(height: 24),
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Text(
                  'Prepared by: ________________________',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ),
              pw.Expanded(
                child: pw.Text(
                  'Verified by: ________________________',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Computer generated - gphms. Cash handover reflects the saved register entry; '
            'opening cash should come from the previous day closing count.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
    return doc.save();
  }

  static pw.Widget _cashHandoverSection(DayBookData data) {
    final h = data.cashHandover;
    final expected =
        h?.expectedClosing ??
        data.suggestedOpeningCash + data.totals.cashMovement;
    return _section('Cash handover (owner)', [
      _row('Opening cash', _money(h?.openingCash ?? data.suggestedOpeningCash)),
      _row(
        'Cash collected',
        _money(h?.cashCollected ?? data.totals.cashCollected),
      ),
      _row('Cash expenses', _money(h?.cashExpenses ?? data.totals.cashSpent)),
      _row('Expected closing', _money(expected)),
      if (h != null) ...[
        _row('Counted closing', _money(h.countedClosing)),
        _row('Handed to owner', _money(h.handoverAmount)),
        if (h.note.trim().isNotEmpty) _row('Note', h.note.trim()),
      ] else
        _row('Handover status', 'Not saved yet'),
      _row(
        'GST applicable',
        h?.gstApplicable ?? data.gstApplicable ? 'Yes' : 'No',
      ),
    ]);
  }

  static String _money(double value) => _inr.format(value);

  static pw.Widget _section(String title, List<pw.Widget> children) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 5),
          ...children,
        ],
      );

  static pw.Widget _row(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: const pw.TextStyle(fontSize: 9)),
        pw.Text(
          value,
          style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
        ),
      ],
    ),
  );
}
