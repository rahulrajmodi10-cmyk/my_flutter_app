import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/day_book.dart';
import '../models/property.dart';
import '../utils/payment_method.dart';
import '../utils/time_format.dart';
import 'day_book_service.dart';
import 'db_service.dart';

/// A 12-hour shift closing report with exact opening and closing times.
///
/// Reuses [DayBookData] for the per-mode totals and reconciliation checks, and
/// adds shift-specific occupancy plus opening/closing cash figures.
class ShiftReportData {
  final DateTime from;
  final DateTime to;
  final DayBookData dayBook;
  final int occupiedRooms;
  final int totalRooms;

  const ShiftReportData({
    required this.from,
    required this.to,
    required this.dayBook,
    required this.occupiedRooms,
    required this.totalRooms,
  });

  /// Opening till cash: the saved handover for this date if present, otherwise
  /// the previous shift's counted closing (or handover amount).
  double get openingCash =>
      dayBook.cashHandover?.openingCash ?? dayBook.suggestedOpeningCash;

  double get closingCash =>
      dayBook.cashHandover?.countedClosing ?? expectedClosing;

  double get expectedClosing => openingCash + dayBook.totals.cashMovement;
}

/// Loads and prints a 12-hour shift report for any half-open [from, to) window.
class ShiftReportService {
  final DbService _db;
  ShiftReportService(this._db);

  /// Default shift: 08:00 → 20:00 (day) or 20:00 → 08:00 (night).
  static DateTime defaultShiftStart(DateTime now) {
    final base = DateTime(now.year, now.month, now.day);
    if (now.hour >= 8 && now.hour < 20) {
      return base.add(const Duration(hours: 8));
    }
    if (now.hour >= 20) return base.add(const Duration(hours: 20));
    return base.subtract(const Duration(days: 1)).add(const Duration(hours: 20));
  }

  static DateTime shiftEnd(DateTime start) =>
      start.add(const Duration(hours: 12));

  static DateTime effectiveArrival(Map<String, dynamic> b) =>
      DayBookService.effectiveArrival(b);

  static DateTime effectiveDeparture(Map<String, dynamic> b) =>
      DayBookService.effectiveDeparture(b);

  Future<ShiftReportData> load({
    required DateTime from,
    required DateTime to,
  }) async {
    final roomsFuture = _db.client.from('room').select('status');
    final bookingsFuture = _db.client
        .from('booking')
        .select(
          'id, room_id, guest_id, check_in, check_out, status, '
          'actual_check_in_at, actual_check_out_at, '
          'check_in_time, check_out_time',
        )
        .neq('status', 'cancelled');

    final results = await Future.wait<dynamic>([roomsFuture, bookingsFuture]);
    final roomRows = (results[0] as List).cast<Map<String, dynamic>>();
    final bookingRows = (results[1] as List).cast<Map<String, dynamic>>();

    // Exact booking rows let arrivals/departures use editable check-in and
    // check-out clock times instead of calendar-date defaults.
    final dayBook = await DayBookService(_db).loadRange(
      from: from,
      to: to,
      bookingRows: bookingRows,
    );

    return ShiftReportData(
      from: from,
      to: to,
      dayBook: dayBook,
      occupiedRooms: roomRows
          .where((r) => (r['status'] ?? '') == 'occupied')
          .length,
      totalRooms: roomRows.length,
    );
  }

  Future<Uint8List> buildPdf({
    required Property property,
    required ShiftReportData data,
    required bool use24,
  }) async {
    final doc = pw.Document();
    final book = data.dayBook;
    final openingLabel = TimeFormat.format(data.from, use24: use24);
    final closingLabel = TimeFormat.format(data.to, use24: use24);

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
            '12-HOUR SHIFT REPORT',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            'Opening: $openingLabel    →    Closing: $closingLabel',
            style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold),
          ),
          if (book.firstActivity != null)
            pw.Text(
              'First entry: ${TimeFormat.format(book.firstActivity!, use24: use24)}'
              '    |    Last entry: ${TimeFormat.format(book.lastActivity!, use24: use24)}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          pw.SizedBox(height: 4),
          pw.Text(
            book.reconciled
                ? 'Auto-reconciled: all checks passed.'
                : 'Auto-reconciliation raised ${book.issues.length} issue(s): ${book.issues.join('; ')}',
            style: pw.TextStyle(
              fontSize: 9,
              color: book.reconciled ? PdfColors.green700 : PdfColors.orange700,
            ),
          ),
          pw.SizedBox(height: 12),
          _section('Cash opening & closing', [
            _row('Opening cash', _money(data.openingCash)),
            _row('Cash collected', _money(book.totals.cashCollected)),
            _row('Cash expenses', _money(book.totals.cashSpent)),
            _row('Expected closing', _money(data.expectedClosing)),
            if (book.cashHandover != null) ...[
              _row('Counted closing', _money(data.closingCash)),
              _row(
                'Handed to owner',
                _money(book.cashHandover!.handoverAmount),
              ),
              if (book.cashHandover!.note.trim().isNotEmpty)
                _row('Note', book.cashHandover!.note.trim()),
            ],
            _row('Total collection (all modes)', _money(book.totals.collectionTotal)),
            _row('Total expenses (all modes)', _money(book.totals.expenseTotal)),
            _row('Net for the shift', _money(book.totals.net)),
            _row(
              'GST applicable',
              book.cashHandover?.gstApplicable ?? book.gstApplicable ? 'Yes' : 'No',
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
                    _money(book.totals.collectionFor(m)),
                    _money(book.totals.expenseFor(m)),
                    _money(book.totals.netFor(m)),
                  ],
                [
                  'Total',
                  _money(book.totals.collectionTotal),
                  _money(book.totals.expenseTotal),
                  _money(book.totals.net),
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
          _section('Operations', [
            _row('Arrivals', '${book.arrivals}'),
            _row('Departures', '${book.departures}'),
            _row('In-house guests', '${book.inHouse}'),
            _row('Occupancy', '${data.occupiedRooms} of ${data.totalRooms} rooms'),
            _row(
              'Billed to folios',
              '${book.chargesPosted} (${_money(book.chargesAmount)})',
            ),
            _row('Receipts recorded', '${book.receipts.length}'),
            _row('Expenses recorded', '${book.expenseEntries.length}'),
          ]),
          pw.SizedBox(height: 12),
          _section(
            'Receipts (${book.receipts.length})',
            book.receipts.isEmpty
                ? [
                    pw.Text(
                      'No receipts recorded in this shift.',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ]
                : [
                    pw.TableHelper.fromTextArray(
                      headers: const ['Time', 'Receipt', 'Guest / room', 'Mode', 'Amount'],
                      data: [
                        for (final e in book.receipts.take(80))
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
                    if (book.receipts.length > 80)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 4),
                        child: pw.Text(
                          'Showing first 80 of ${book.receipts.length} receipts.',
                          style: const pw.TextStyle(fontSize: 9),
                        ),
                      ),
                  ],
          ),
          pw.SizedBox(height: 10),
          _section(
            'Expenses (${book.expenseEntries.length})',
            book.expenseEntries.isEmpty
                ? [
                    pw.Text(
                      'No expenses recorded in this shift.',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ]
                : [
                    pw.TableHelper.fromTextArray(
                      headers: const ['Time', 'Details', 'Mode', 'Amount'],
                      data: [
                        for (final e in book.expenseEntries.take(80))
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
                    if (book.expenseEntries.length > 80)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 4),
                        child: pw.Text(
                          'Showing first 80 of ${book.expenseEntries.length} expenses.',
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
          pw.SizedBox(height: 10),
          pw.Text(
            'Computer generated - gphms. Opening cash comes from the previous '
            'saved handover; closing count is recorded in the cash handover card.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
    return doc.save();
  }

  static String _money(double v) =>
      NumberFormat.currency(locale: 'en_IN', symbol: 'Rs ').format(v);

  static pw.Widget _section(String title, List<pw.Widget> children) => pw.Column(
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
