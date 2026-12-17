import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../models/booking.dart';
import '../models/guest.dart';
import '../models/property.dart';
import '../models/room.dart';
import '../models/staff.dart';

/// Wrap a realtime stream: if the websocket fails (e.g. blocked network /
/// proxy / no Supabase realtime on the project), fall back to polling REST
/// every [pollInterval] instead of surfacing an error to the UI.
Stream<List<T>> _realtimeOrPoll<T>({
  required Stream<List<T>> realtime,
  required Future<List<T>> Function() fetch,
  Duration pollInterval = const Duration(seconds: 15),
}) {
  late final StreamController<List<T>> controller;
  StreamSubscription<List<T>>? sub;
  Timer? timer;
  var fellBack = false;

  Future<void> poll() async {
    try {
      controller.add(await fetch());
    } catch (e, st) {
      controller.addError(e, st);
    }
  }

  void startPolling() {
    if (fellBack) return;
    fellBack = true;
    poll();
    timer = Timer.periodic(pollInterval, (_) => poll());
  }

  controller = StreamController<List<T>>(
    onListen: () {
      sub = realtime.listen(
        (data) {
          if (fellBack) {
            fellBack = false;
            timer?.cancel();
            timer = null;
          }
          controller.add(data);
        },
        onError: (_) => startPolling(),
        onDone: startPolling,
      );
    },
    onCancel: () async {
      await sub?.cancel();
      timer?.cancel();
    },
  );
  return controller.stream;
}

/// Thin wrapper over the Supabase client: queries, RPCs, realtime streams.
class DbService {
  final SupabaseClient _client;
  DbService(this._client);

  SupabaseClient get client => _client;

  // --- auth / staff ---------------------------------------------------------

  Stream<AuthState> get onAuthStateChange => _client.auth.onAuthStateChange;

  /// Front-desk login: staff email + PIN (PIN is the Supabase Auth password).
  Future<Staff> signInWithPin(String email, String pin) async {
    final res = await _client.auth.signInWithPassword(
      email: email.trim(),
      password: pin,
    );
    final user = res.user;
    if (user == null) throw const AuthException('Login failed');
    final row = await _client
        .from('staff')
        .select()
        .eq('id', user.id)
        .maybeSingle();
    if (row == null) {
      await _client.auth.signOut();
      throw Exception('No staff profile for this account');
    }
    return Staff.fromJson(row);
  }

  Future<void> signOut() => _client.auth.signOut();

  Future<Staff?> currentStaff() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    final row = await _client.from('staff').select().eq('id', user.id).maybeSingle();
    return row == null ? null : Staff.fromJson(row);
  }

  // --- property / catalog ---------------------------------------------------

  Future<Property> property() async {
    final row = await _client.from('property').select().eq('id', 1).single();
    return Property.fromJson(row);
  }

  Stream<List<Room>> roomsStream() => _realtimeOrPoll(
        realtime: _client
            .from('room')
            .stream(primaryKey: ['id'])
            .order('number')
            .map((rows) => rows.map(Room.fromJson).toList()),
        fetch: () async => (await _client.from('room').select().order('number'))
            .map(Room.fromJson)
            .toList(),
      );

  Future<List<RoomCategory>> roomCategories() async {
    final rows = await _client.from('room_category').select().order('base_price');
    return rows.map(RoomCategory.fromJson).toList();
  }

  Future<List<ExtraItem>> extraItems() async {
    final rows = await _client.from('extra_item').select().order('name');
    return rows.map(ExtraItem.fromJson).toList();
  }

  // --- guests ---------------------------------------------------------------

  Future<Guest> findGuestByPhone(String phone) async {
    final row = await _client.from('guest').select().eq('phone', phone).maybeSingle();
    if (row == null) throw Exception('not found');
    return Guest.fromJson(row);
  }

  Future<Guest> createGuest(Guest guest) async {
    final row = await _client.from('guest').insert(guest.toInsert()).select().single();
    return Guest.fromJson(row);
  }

  /// Total number of guests on record (dashboard stat).
  Future<int> guestCount() async {
    final res = await _client.from('guest').select('id');
    return res.length;
  }

  /// Recent audit-log entries (admin only — enforced by RLS).
  Future<List<Map<String, dynamic>>> auditLog({int limit = 200}) async {
    final rows = await _client
        .from('audit_log')
        .select('id, staff_id, action, entity, entity_id, details, at')
        .order('id', ascending: false)
        .limit(limit);
    return rows;
  }

  /// Number of guests who are currently checked in.
  Future<int> inHouseGuestCount() async {
    final rows = await _client
        .from('booking')
        .select('guest_id')
        .eq('status', 'checked-in');
    return rows.length;
  }

  // --- bookings -------------------------------------------------------------

  Stream<List<Booking>> activeBookingsStream() => _realtimeOrPoll(
        realtime: _client
            .from('booking')
            .stream(primaryKey: ['id'])
            .order('check_in')
            .map((rows) => rows
                .map(Booking.fromJson)
                .where((b) => b.status == 'booked' || b.status == 'checked-in')
                .toList()),
        fetch: () async => (await _client
                .from('booking')
                .select()
                .inFilter('status', ['booked', 'checked-in'])
                .order('check_in'))
            .map(Booking.fromJson)
            .toList(),
      );

  Future<Booking> createBooking(Booking booking) async {
    // The no_overlap_per_room exclusion constraint rejects double bookings.
    final row = await _client
        .from('booking')
        .insert({...booking.toInsert(), 'created_by': _client.auth.currentUser?.id})
        .select()
        .single();
    return Booking.fromJson(row);
  }

  Future<void> setRoomStatus(String roomId, String status) =>
      _client.from('room').update({'status': status}).eq('id', roomId);

  /// Override the nightly rate for one room. Pass null to clear the override
  /// and fall back to the category's base price.
  Future<void> setRoomPriceOverride(String roomId, double? price) =>
      _client.from('room').update({'price_override': price}).eq('id', roomId);

  // --- admin: rooms & categories -------------------------------------------

  Future<Room> addRoom({
    required String number,
    required String categoryId,
    required int floor,
  }) async {
    final row = await _client
        .from('room')
        .insert({'number': number, 'category_id': categoryId, 'floor': floor})
        .select()
        .single();
    return Room.fromJson(row);
  }

  /// Delete a room (admin). Bookings reference rooms, so only delete rooms
  /// with no booking history; the UI blocks deleting occupied rooms.
  Future<void> deleteRoom(String roomId) =>
      _client.from('room').delete().eq('id', roomId);

  Future<RoomCategory> addCategory({
    required String name,
    required double basePrice,
    String sacCode = '996331',
    double gstRate = 12,
  }) async {
    final row = await _client
        .from('room_category')
        .insert({
          'name': name,
          'base_price': basePrice,
          'sac_code': sacCode,
          'gst_rate': gstRate,
        })
        .select()
        .single();
    return RoomCategory.fromJson(row);
  }

  Future<void> setBookingStatus(String bookingId, String status) =>
      _client.from('booking').update({'status': status}).eq('id', bookingId);

  /// Check-in flow: booking -> checked-in, room -> occupied, folio opened,
  /// and any advance is posted as the first payment (idempotent).
  Future<void> checkInBooking(String bookingId) async {
    final row = await _client.from('booking').select().eq('id', bookingId).single();
    await _client.from('booking').update({'status': 'checked-in'}).eq('id', bookingId);
    await setRoomStatus(row['room_id'] as String, 'occupied');
    var folio = await folioForBooking(bookingId);
    folio ??= await openFolio(bookingId);
    final advance = (row['advance'] as num?)?.toDouble() ?? 0;
    if (advance > 0) {
      final existing = await _client
          .from('payment')
          .select('id')
          .eq('folio_id', folio.id)
          .limit(1);
      if (existing.isEmpty) {
        await addPayment(folioId: folio.id, amount: advance, method: 'cash');
      }
    }
  }

  /// Latest active booking for a room ('booked' or 'checked-in'), if any.
  Future<Map<String, dynamic>?> activeBookingForRoom(String roomId) async {
    final row = await _client
        .from('booking')
        .select()
        .eq('room_id', roomId)
        .inFilter('status', ['booked', 'checked-in'])
        .order('check_in', ascending: false)
        .limit(1)
        .maybeSingle();
    return row;
  }

  // --- admin: property / extras / staff --------------------------------------

  Future<void> updateProperty(Map<String, dynamic> fields) =>
      _client.from('property').update(fields).eq('id', 1);

  Future<void> addExtra({
    required String name,
    required double price,
    String sacCode = '996331',
    double gstRate = 18,
  }) =>
      _client.from('extra_item').insert({
        'name': name,
        'price': price,
        'sac_code': sacCode,
        'gst_rate': gstRate,
      });

  Future<void> deleteExtra(String id) =>
      _client.from('extra_item').delete().eq('id', id);

  Future<List<Map<String, dynamic>>> listStaff() async {
    final rows = await _client.from('staff').select('id, name, email, role').order('name');
    return rows.cast<Map<String, dynamic>>();
  }

  /// Create a staff account: a Supabase Auth user (email + PIN) plus the
  /// matching `staff` row.
  ///
  /// The signup call goes over plain HTTP with the anon key so that the
  /// admin's own session is NOT replaced by the newly created user's session
  /// (which is what happens when it is done through the auth client).
  Future<Map<String, dynamic>> createStaff({
    required String name,
    required String email,
    required String pin,
    required String role,
  }) async {
    if (pin.length < 6) {
      throw Exception('PIN must be at least 6 characters');
    }
    final res = await http.post(
      Uri.parse('${SupabaseConfig.url}/auth/v1/signup'),
      headers: {
        'apikey': SupabaseConfig.anonKey,
        'Authorization': 'Bearer ${SupabaseConfig.anonKey}',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'email': email.trim(),
        'password': pin,
        'data': {'name': name.trim()},
      }),
    );
    Map<String, dynamic> body = {};
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      // fall through to the generic error below
    }
    if (res.statusCode != 200) {
      final msg = (body['msg'] ?? body['error_description'] ?? body['message'] ?? 'signup failed')
          .toString();
      throw Exception(_friendlyAuthError(msg));
    }
    final id = body['id'] as String?;
    if (id == null) throw Exception('Signup did not return a user id');

    final row = await _client
        .from('staff')
        .insert({
          'id': id,
          'name': name.trim(),
          'email': email.trim().toLowerCase(),
          'role': role,
        })
        .select()
        .single();
    return row;
  }

  static String _friendlyAuthError(String msg) {
    final m = msg.toLowerCase();
    if (m.contains('already registered') || m.contains('already been registered')) {
      return 'That email already has an account';
    }
    if (m.contains('password')) return 'PIN rejected: $msg';
    if (m.contains('email rate limit') || m.contains('rate limit')) {
      return 'Too many signups right now — wait a minute and try again';
    }
    return msg;
  }

  /// Change a staff member's role (admin only — enforced by RLS).
  Future<void> updateStaffRole(String id, String role) =>
      _client.from('staff').update({'role': role}).eq('id', id);

  /// Remove a staff profile. The auth user stays but loses all access
  /// (no `staff` row => is_staff() is false => RLS denies everything).
  Future<void> removeStaff(String id) => _client.from('staff').delete().eq('id', id);

  /// Change the signed-in user's own PIN (Supabase Auth password).
  Future<void> changeOwnPin(String newPin) async {
    if (newPin.length < 6) throw Exception('PIN must be at least 6 characters');
    await _client.auth.updateUser(UserAttributes(password: newPin));
  }

  /// Email a password-reset link to a staff member so they can set a new PIN.
  Future<void> sendPinReset(String email) => _client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: 'https://rahulrajmodi10-cmyk.github.io/my_flutter_app/',
      );

  // --- reports --------------------------------------------------------------

  /// Bookings arriving on [date] (or departing, when [arrivals] is false),
  /// with the room number and guest details embedded.
  Future<List<Map<String, dynamic>>> bookingsOnDate(
    String date, {
    bool arrivals = true,
  }) async {
    final rows = await _client
        .from('booking')
        .select(
          'id, check_in, check_out, status, source, adults, rate, '
          'room!inner(number), guest!inner(name, phone)',
        )
        .eq(arrivals ? 'check_in' : 'check_out', date)
        .neq('status', 'cancelled')
        .order('check_in');
    return rows.cast<Map<String, dynamic>>();
  }

  /// In-house bookings (guests currently staying).
  Future<List<Map<String, dynamic>>> inHouseBookings() async {
    final rows = await _client
        .from('booking')
        .select(
          'id, check_in, check_out, status, source, adults, rate, '
          'room!inner(number), guest!inner(name, phone)',
        )
        .eq('status', 'checked-in')
        .order('check_out');
    return rows.cast<Map<String, dynamic>>();
  }

  /// Open folios with their charges/payments totals (for outstanding dues).
  Future<List<OpenFolio>> openFolios() async {
    final rows = await _client
        .from('folio')
        .select(
          'id, booking_id, '
          'booking!inner(check_in, check_out, room!inner(number), guest!inner(name, phone))',
        )
        .eq('status', 'open');
    if (rows.isEmpty) return [];

    final ids = rows.map((r) => r['id'] as String).toList();
    final chargeRows = await _client
        .from('charge')
        .select('folio_id, amount')
        .inFilter('folio_id', ids);
    final payRows = await _client
        .from('payment')
        .select('folio_id, amount')
        .inFilter('folio_id', ids);

    double sumFor(List<Map<String, dynamic>> list, String folioId) => list
        .where((r) => r['folio_id'] == folioId)
        .fold<double>(0, (s, r) => s + (r['amount'] as num).toDouble());

    final out = <OpenFolio>[];
    for (final r in rows) {
      final booking = (r['booking'] as Map<String, dynamic>?) ?? const {};
      final room = (booking['room'] as Map<String, dynamic>?) ?? const {};
      final guest = (booking['guest'] as Map<String, dynamic>?) ?? const {};
      final id = r['id'] as String;
      out.add(OpenFolio(
        id: id,
        bookingId: r['booking_id'] as String,
        roomNumber: (room['number'] ?? '—').toString(),
        guestName: (guest['name'] ?? 'Guest').toString(),
        guestPhone: (guest['phone'] ?? '').toString(),
        checkIn: DateTime.tryParse((booking['check_in'] ?? '').toString()) ?? DateTime.now(),
        checkOut: DateTime.tryParse((booking['check_out'] ?? '').toString()) ?? DateTime.now(),
        charges: sumFor(chargeRows, id),
        payments: sumFor(payRows, id),
      ));
    }
    out.sort((a, b) => b.balance.compareTo(a.balance));
    return out;
  }

  /// Total payments received in the half-open date range [from, to).
  Future<double> revenueBetween(String from, String to) async {
    final rows = await _client
        .from('payment')
        .select('amount')
        .gte('paid_at', from)
        .lt('paid_at', to);
    return rows.fold<double>(0, (s, r) => s + (r['amount'] as num).toDouble());
  }

  /// Payments grouped by method in the half-open date range [from, to).
  Future<Map<String, double>> salesByMethod(String from, String to) async {
    final rows = await _client
        .from('payment')
        .select('amount, method')
        .gte('paid_at', from)
        .lt('paid_at', to);
    final map = <String, double>{};
    for (final r in rows) {
      final m = (r['method'] ?? 'other').toString();
      map[m] = (map[m] ?? 0) + (r['amount'] as num).toDouble();
    }
    return map;
  }

  /// Count of bookings per source (OTA / direct / walk-in) for a date range.
  Future<Map<String, int>> bookingSources(String from, String to) async {
    final rows = await _client
        .from('booking')
        .select('source')
        .gte('check_in', from)
        .lt('check_in', to);
    final map = <String, int>{};
    for (final r in rows) {
      final s = (r['source'] ?? 'other').toString();
      map[s] = (map[s] ?? 0) + 1;
    }
    return map;
  }

  // --- folio ----------------------------------------------------------------

  Future<Folio> openFolio(String bookingId) async {
    final row = await _client
        .from('folio')
        .insert({'booking_id': bookingId})
        .select()
        .single();
    return Folio.fromJson(row);
  }

  Future<Folio?> folioForBooking(String bookingId) async {
    final row = await _client
        .from('folio')
        .select()
        .eq('booking_id', bookingId)
        .maybeSingle();
    return row == null ? null : Folio.fromJson(row);
  }

  Stream<List<Charge>> chargesStream(String folioId) => _realtimeOrPoll(
        realtime: _client
            .from('charge')
            .stream(primaryKey: ['id'])
            .eq('folio_id', folioId)
            .order('posted_at')
            .map((rows) => rows.map(Charge.fromJson).toList()),
        fetch: () async => (await _client
                .from('charge')
                .select()
                .eq('folio_id', folioId)
                .order('posted_at'))
            .map(Charge.fromJson)
            .toList(),
      );

  Stream<List<Payment>> paymentsStream(String folioId) => _realtimeOrPoll(
        realtime: _client
            .from('payment')
            .stream(primaryKey: ['id'])
            .eq('folio_id', folioId)
            .order('paid_at')
            .map((rows) => rows.map(Payment.fromJson).toList()),
        fetch: () async => (await _client
                .from('payment')
                .select()
                .eq('folio_id', folioId)
                .order('paid_at'))
            .map(Payment.fromJson)
            .toList(),
      );

  Future<void> addCharge({
    required String folioId,
    required String type,
    required String description,
    required int qty,
    required double amount,
    required String sacCode,
    required double gstRate,
  }) =>
      _client.from('charge').insert({
        'folio_id': folioId,
        'type': type,
        'description': description,
        'qty': qty,
        'amount': amount,
        'sac_code': sacCode,
        'gst_rate': gstRate,
        'posted_by': _client.auth.currentUser?.id,
      });

  /// Next receipt number.
  ///
  /// Uses the `next_receipt_no()` Postgres function, which allocates the
  /// number atomically. Reading `max(receipt_no)` and adding 1 (the old
  /// approach) let two receptionists taking a payment at the same time get
  /// the same receipt number.
  ///
  /// If the function has not been installed yet (see
  /// `supabase/security_fixes.sql`) this falls back to the old max+1 logic so
  /// payments keep working.
  Future<int> nextReceiptNo() async {
    try {
      final res = await _client.rpc('next_receipt_no');
      return (res as num).toInt();
    } catch (_) {
      final row = await _client
          .from('payment')
          .select('receipt_no')
          .order('receipt_no', ascending: false)
          .limit(1)
          .maybeSingle();
      return (row == null ? 0 : row['receipt_no'] as int) + 1;
    }
  }

  Future<void> addPayment({
    required String folioId,
    required double amount,
    required String method,
  }) async {
    final receiptNo = await nextReceiptNo();
    await _client.from('payment').insert({
      'folio_id': folioId,
      'amount': amount,
      'method': method,
      'receipt_no': receiptNo,
      'received_by': _client.auth.currentUser?.id,
    });
  }

  Future<String> nextInvoiceNumber(String fy, String prefix) async {
    final res = await _client.rpc('next_invoice_number', params: {
      'p_fy': fy,
      'p_prefix': prefix,
    });
    return res as String;
  }

  /// Post nightly room charges for every checked-in booking.
  ///
  /// Calls the `post_nightly_room_charges(p_date)` Postgres function, which
  /// posts one 'room' charge per night stayed that has not been charged yet.
  /// It is idempotent — running it twice for the same date posts nothing the
  /// second time. Returns the number of charges posted.
  ///
  /// `date` is the night to audit *up to* (usually today). Pass yesterday to
  /// backfill a missed night.
  Future<int> runNightAudit({DateTime? date}) async {
    final d = date ?? DateTime.now();
    final res = await _client.rpc('post_nightly_room_charges', params: {
      'p_date': '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}',
    });
    return (res as num).toInt();
  }

  Future<void> saveInvoice({
    required String folioId,
    required String number,
    required String fy,
    required double taxable,
    required double cgst,
    required double sgst,
    required double igst,
    required double total,
    String? pdfUrl,
  }) =>
      _client.from('invoice').insert({
        'folio_id': folioId,
        'number': number,
        'fy': fy,
        'taxable': taxable,
        'cgst': cgst,
        'sgst': sgst,
        'igst': igst,
        'total': total,
        'pdf_url': pdfUrl,
      });

  // --- storage (private buckets) -------------------------------------------

  Future<String> uploadPrivate(String bucket, String path, Uint8List bytes) async {
    await _client.storage.from(bucket).uploadBinary(path, bytes);
    return path;
  }

  Future<String> signedUrl(String bucket, String path, {int expiresIn = 3600}) =>
      _client.storage.from(bucket).createSignedUrl(path, expiresIn);
}

/// An open folio with its running totals — used by the reports screen.
class OpenFolio {
  final String id;
  final String bookingId;
  final String roomNumber;
  final String guestName;
  final String guestPhone;
  final DateTime checkIn;
  final DateTime checkOut;
  final double charges;
  final double payments;

  const OpenFolio({
    required this.id,
    required this.bookingId,
    required this.roomNumber,
    required this.guestName,
    required this.guestPhone,
    required this.checkIn,
    required this.checkOut,
    required this.charges,
    required this.payments,
  });

  double get balance => charges - payments;
  int get nights => checkOut.difference(checkIn).inDays;
}
