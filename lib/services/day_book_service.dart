import '../models/day_book.dart';
import 'db_service.dart';

/// Loads everything needed for one day's auto-reconciled closing report.
///
/// All reads are bounded to a local-calendar-day window expressed as UTC ISO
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

  Future<DayBookData> load(DateTime date) async {
    final day = DateTime(date.year, date.month, date.day);
    final from = startOfDay(day);
    final to = from.add(const Duration(days: 1));
    final fromIso = from.toIso8601String();
    final toIso = to.toIso8601String();
    final dayStr = isoDay(day);

    // Independent aggregate totals: the reconciliation compares these with
    // the sum of the detailed rows shown in the Day Book.
    final collectionFuture = _db.revenueBetween(fromIso, toIso);
    final expenseTotalsFuture = _db.expensesByMethodBetween(from, to);
    final arrivalsFuture = _db.bookingsOnDate(dayStr, arrivals: true);
    final departuresFuture = _db.bookingsOnDate(dayStr, arrivals: false);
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
    final expenseFuture = _db.expenses(from: from, to: to, limit: 1000);
    final handoverFuture = _db.cashHandoverFor(day);
    final suggestedOpeningFuture = _db.latestCashClosingBefore(day);
    final propertyGstFuture = _db
        .property()
        .then((p) => p.gstApplicable)
        .catchError((_) => true);

    await Future.wait([
      collectionFuture,
      expenseTotalsFuture,
      arrivalsFuture,
      departuresFuture,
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
    final bookingIds = folioToBooking.values.toSet().toList();
    final bookings = await _rows(
      table: 'booking',
      column: 'id',
      ids: bookingIds,
      select: 'id, room_id, guest_id',
    );
    final bookingToRoom = <String, String>{
      for (final b in bookings)
        b['id'] as String: (b['room_id'] as String?) ?? '',
    };
    final bookingToGuest = <String, String>{
      for (final b in bookings)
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

    return DayBookData.build(
      date: day,
      receipts: receipts,
      expenseEntries: expenseEntries,
      arrivals: (await arrivalsFuture).length,
      departures: (await departuresFuture).length,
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
    );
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
