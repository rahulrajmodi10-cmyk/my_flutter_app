import '../models/day_book.dart';
import 'db_service.dart';

/// Loads everything needed for one day's (or one 12-hour shift's)
/// auto-reconciled closing report.
///
/// All reads are bounded to a local-calendar-window expressed as UTC ISO
/// strings, so timestamptz columns (paid_at, incurred_at, posted_at) are not
/// shifted by the database session's timezone.
class DayBookService {
  final DbService _db;
  DayBookService(this._db);

  static String isoDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime startOfDay(DateTime d) =>
      DateTime(d.year, d.month, d.day).toUtc();

  Future<DayBookData> load(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final from = startOfDay(day);
    return loadRange(from: from, to: from.add(const Duration(days: 1)));
  }

  /// Loads a half-open [from, to) window. When [bookingRows] is supplied,
  /// arrivals/departures use exact check-in / check-out timestamps instead of
  /// calendar dates (used by the 12-hour shift report).
  Future<DayBookData> loadRange({
    required DateTime from,
    required DateTime to,
    List<Map<String, dynamic>>? bookingRows,
  }) async {
    final fromUtc = from.toUtc();
    final toUtc = to.toUtc();
    final fromIso = fromUtc.toIso8601String();
    final toIso = toUtc.toIso8601String();
    final day = DateTime(from.year, from.month, from.day);
    final dayStr = isoDay(day);

    // Independent aggregate totals: the reconciliation compares these with
    // the sum of the detailed rows shown in the Day Book.
    final collectionFuture = _db.revenueBetween(fromIso, toIso);
    final expenseTotalsFuture = _db.expensesByMethodBetween(fromUtc, toUtc);
    final bookingsOnDateFuture = bookingRows == null
        ? _db.bookingsOnDate(dayStr, arrivals: true)
        : Future<List<Map<String, dynamic>>>.value(const []);
    final departuresOnDateFuture = bookingRows == null
        ? _db.bookingsOnDate(dayStr, arrivals: false)
        : Future<List<Map<String, dynamic>>>.value(const []);
    final inHouseFuture = _db.inHouseBookings();
    final chargesFuture = _db.client
        .from('charge')
        .select('id, amount')
        .gte('posted_at', fromIso)
        .lt('posted_at', toIso);
    final paymentFuture = _db.client
        .from('payment')
        .select('id, folio_id, amount, method, receipt_no, paid_at')
        .gte('paid_at', fromIso)
        .lt('paid_at', toIso)
        .order('paid_at');
    final expenseFuture = _db.expenses(from: fromUtc, to: toUtc, limit: 1000);
    final handoverFuture = _db.cashHandoverFor(day);
    final suggestedOpeningFuture = _db.latestCashClosingBefore(day);
    final propertyGstFuture = _db
        .property()
        .then((p) => p.gstApplicable)
        .catchError((_) => true);

    await Future.wait<dynamic>([
      collectionFuture,
      expenseTotalsFuture,
      bookingsOnDateFuture,
      departuresOnDateFuture,
      inHouseFuture,
      chargesFuture,
      paymentFuture,
      expenseFuture,
      handoverFuture,
      suggestedOpeningFuture,
      propertyGstFuture,
    ]);

    final paymentRows = (await paymentFuture).cast<Map<String, dynamic>>();
    final expenses = await expenseFuture;
    final chargeRows = (await chargesFuture).cast<Map<String, dynamic>>();

    // Resolve room/guest labels without relying on PostgREST nested embeds
    // (which vary with RLS grants across installations).
    final folioIds = paymentRows
        .map((r) => r['folio_id'] as String)
        .toSet()
        .toList();
    final folios = await _rows(
      table: 'folio',
      column: 'id',
      ids: folioIds,
      select: 'id, booking_id',
    );
    final folioToBooking = <String, String>{
      for (final f in folios) f['id'] as String: f['booking_id'] as String,
    };
    final bookingMap = <String, Map<String, dynamic>>{
      for (final b in bookingRows ?? const <Map<String, dynamic>>[])
        b['id'] as String: b,
    };
    final missingBookingIds = folioToBooking.values
        .where((id) => !bookingMap.containsKey(id))
        .toSet()
        .toList();
    if (missingBookingIds.isNotEmpty) {
      final extra = await _rows(
        table: 'booking',
        column: 'id',
        ids: missingBookingIds,
        select: 'id, room_id, guest_id',
      );
      for (final b in extra) {
        bookingMap[b['id'] as String] = b;
      }
    }
    final bookingToRoom = <String, String>{
      for (final b in bookingMap.values)
        b['id'] as String: (b['room_id'] as String?) ?? '',
    };
    final bookingToGuest = <String, String>{
      for (final b in bookingMap.values)
        b['id'] as String: (b['guest_id'] as String?) ?? '',
    };
    final roomIds = bookingToRoom.values
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    final guestIds = bookingToGuest.values
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    final rooms = await _rows(
      table: 'room',
      column: 'id',
      ids: roomIds,
      select: 'id, number',
    );
    final guests = await _rows(
      table: 'guest',
      column: 'id',
      ids: guestIds,
      select: 'id, name',
    );
    final roomNumbers = <String, String>{
      for (final r in rooms) r['id'] as String: (r['number'] ?? '—').toString(),
    };
    final guestNames = <String, String>{
      for (final g in guests)
        g['id'] as String: (g['name'] ?? 'Guest').toString(),
    };

    final receipts = paymentRows.map((p) {
      final folioId = p['folio_id'] as String;
      final bookingId = folioToBooking[folioId] ?? '';
      final room = roomNumbers[bookingToRoom[bookingId]] ?? '—';
      final guest = guestNames[bookingToGuest[bookingId]] ?? 'Guest';
      final no = p['receipt_no'] as int?;
      return DayBookEntry(
        id: p['id'] as String,
        title:
            'Receipt #${no ?? '-'} — ${(p['method'] ?? 'other').toString().toUpperCase()}',
        subtitle: 'Room $room · $guest',
        method: (p['method'] ?? 'other').toString(),
        amount: (p['amount'] as num).toDouble(),
        at: DateTime.parse(p['paid_at'] as String).toLocal(),
        reference: no == null ? '-' : '#$no',
        receiptNo: no,
        isExpense: false,
      );
    }).toList();

    final expenseEntries = expenses.map((e) {
      return DayBookEntry(
        id: e.id,
        title: e.description.isEmpty
            ? _categoryLabel(e.category)
            : e.description,
        subtitle: _categoryLabel(e.category),
        method: e.method,
        amount: e.amount,
        at: e.incurredAt.toLocal(),
        reference: e.id.substring(0, e.id.length > 8 ? 8 : e.id.length),
        isExpense: true,
      );
    }).toList();

    final declaredExpense = (await expenseTotalsFuture).values.fold<double>(
      0,
      (s, v) => s + v,
    );

    final arrivals = bookingRows == null
        ? (await bookingsOnDateFuture).length
        : bookingRows
            .where((b) {
              final t = effectiveArrival(b);
              return !t.isBefore(fromUtc) && t.isBefore(toUtc);
            })
            .length;
    final departures = bookingRows == null
        ? (await departuresOnDateFuture).length
        : bookingRows
            .where((b) {
              final t = effectiveDeparture(b);
              return !t.isBefore(fromUtc) && t.isBefore(toUtc);
            })
            .length;

    return DayBookData.build(
      date: day,
      receipts: receipts,
      expenseEntries: expenseEntries,
      arrivals: arrivals,
      departures: departures,
      inHouse: (await inHouseFuture).length,
      chargesPosted: chargeRows.length,
      chargesAmount: chargeRows.fold<double>(
        0,
        (s, r) => s + (r['amount'] as num).toDouble(),
      ),
      declaredCollection: await collectionFuture,
      declaredExpense: declaredExpense,
      cashHandover: await handoverFuture,
      suggestedOpeningCash: await suggestedOpeningFuture ?? 0,
      gstApplicable: await propertyGstFuture,
      openingAt: fromUtc.toLocal(),
      closingAt: toUtc.toLocal(),
    );
  }

  /// Exact arrival clock time for a booking. Prefers the editable actual
  /// check-in timestamp, falling back to 14:00 on the calendar check-in date.
  static DateTime effectiveArrival(Map<String, dynamic> b) {
    final raw = b['actual_check_in_at'] ?? b['check_in_time'];
    final t = DateTime.tryParse((raw ?? '').toString());
    if (t != null) return t.toUtc();
    final d = DateTime.tryParse('${b['check_in']}');
    return d == null
        ? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)
        : DateTime.utc(d.year, d.month, d.day, 14);
  }

  /// Exact departure clock time for a booking. Prefers the editable actual
  /// check-out timestamp, falling back to 12:00 on the calendar check-out date.
  static DateTime effectiveDeparture(Map<String, dynamic> b) {
    final raw = b['actual_check_out_at'] ?? b['check_out_time'];
    final t = DateTime.tryParse((raw ?? '').toString());
    if (t != null) return t.toUtc();
    final d = DateTime.tryParse('${b['check_out']}');
    return d == null
        ? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)
        : DateTime.utc(d.year, d.month, d.day, 12);
  }

  Future<List<Map<String, dynamic>>> _rows({
    required String table,
    required String column,
    required List<String> ids,
    required String select,
  }) async {
    if (ids.isEmpty) return const [];
    final rows = await _db.client
        .from(table)
        .select(select)
        .inFilter(column, ids);
    return rows.cast<Map<String, dynamic>>();
  }

  static String _categoryLabel(String category) {
    final label = category.isEmpty ? 'other' : category;
    return label[0].toUpperCase() + label.substring(1);
  }
}
