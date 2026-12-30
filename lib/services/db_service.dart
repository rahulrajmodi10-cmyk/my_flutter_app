import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import 'invoice_service.dart';
import '../models/booking.dart';
import '../models/cash_handover.dart';
import '../models/guest.dart';
import '../models/property.dart';
import '../models/expense.dart';
import '../models/room.dart';
import '../models/staff.dart';
import '../utils/payment_method.dart';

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
    try {
      final row = await _client
          .from('staff')
          .select()
          .eq('id', user.id)
          .maybeSingle();
      if (row == null) {
        throw Exception('No staff profile for this account');
      }
      return Staff.fromJson(row);
    } catch (_) {
      // Any failure after authentication must not leave a live session for a
      // login the UI reported as failed.
      await _client.auth.signOut();
      rethrow;
    }
  }

  Future<void> signOut() => _client.auth.signOut();

  Future<Staff?> currentStaff() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    final row = await _client
        .from('staff')
        .select()
        .eq('id', user.id)
        .maybeSingle();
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
    fetch: () async =>
        (await _client.from('room').select().order('number'))
            .map(Room.fromJson)
            .toList(),
  );

  Future<List<Room>> rooms() async {
    final rows = await _client.from('room').select().order('number');
    return rows.map(Room.fromJson).toList();
  }

  Future<List<RoomCategory>> roomCategories() async {
    final rows = await _client
        .from('room_category')
        .select()
        .order('base_price');
    return rows.map(RoomCategory.fromJson).toList();
  }

  Future<List<ExtraItem>> extraItems() async {
    final rows = await _client.from('extra_item').select().order('name');
    return rows.map(ExtraItem.fromJson).toList();
  }

  /// Realtime catalog streams (with the same polling fallback as rooms), so
  /// categories/extras added on another device appear without a restart.
  Stream<List<RoomCategory>> roomCategoriesStream() => _realtimeOrPoll(
    realtime: _client
        .from('room_category')
        .stream(primaryKey: ['id'])
        .order('base_price')
        .map((rows) => rows.map(RoomCategory.fromJson).toList()),
    fetch: roomCategories,
  );

  Stream<List<ExtraItem>> extraItemsStream() => _realtimeOrPoll(
    realtime: _client
        .from('extra_item')
        .stream(primaryKey: ['id'])
        .order('name')
        .map((rows) => rows.map(ExtraItem.fromJson).toList()),
    fetch: extraItems,
  );

  // --- guests ---------------------------------------------------------------

  /// Throws Exception('not found') when no guest has this phone; other
  /// errors (network/RLS) propagate distinctly so callers don't mistake a
  /// failure for "new guest" and create a duplicate. Takes the earliest
  /// match so legacy duplicate phones never crash the lookup (maybeSingle
  /// throws on >1 row).
  Future<Guest> findGuestByPhone(String phone) async {
    final rows = await _client
        .from('guest')
        .select()
        .eq('phone', phone)
        .order('created_at')
        .limit(1);
    if (rows.isEmpty) throw Exception('not found');
    return Guest.fromJson(rows.first);
  }

  /// Find a guest with this phone AND matching name (case-insensitive).
  /// A shared/reused phone number with a different guest name must not merge
  /// two different people or rename the earlier guest's history.
  Future<Guest?> findGuestMatching(String phone, String name) async {
    final rows = await _client
        .from('guest')
        .select()
        .eq('phone', phone)
        .order('created_at');
    final wanted = name.trim().toLowerCase();
    for (final row in rows) {
      final existing = ((row['name'] as String?) ?? '').trim().toLowerCase();
      if (existing == wanted) return Guest.fromJson(row);
    }
    return null;
  }

  Future<void> setGuestStateCode(String guestId, String stateCode) =>
      _client.from('guest').update({'state_code': stateCode}).eq('id', guestId);

  /// Apply front-desk edits to an existing guest (found by phone) instead of
  /// silently discarding them when the booking is submitted.
  Future<void> updateGuestDetails(
    String guestId, {
    required String name,
    required String? email,
    required String? gstin,
    required String? stateCode,
  }) => _client
      .from('guest')
      .update({
        'name': name,
        'email': email,
        'gstin': gstin,
        'state_code': stateCode,
      })
      .eq('id', guestId);

  Future<Guest> createGuest(Guest guest) async {
    final row = await _client
        .from('guest')
        .insert(guest.toInsert())
        .select()
        .single();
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
        // Server-side filter (like the fetch branch): without it every
        // device syncs the whole booking history forever.
        .inFilter('status', ['booked', 'checked-in'])
        .order('check_in')
        .map((rows) => rows.map(Booking.fromJson).toList()),
    fetch: () async =>
        (await _client
                .from('booking')
                .select()
                .inFilter('status', ['booked', 'checked-in'])
                .order('check_in'))
            .map(Booking.fromJson)
            .toList(),
  );

  /// Active bookings joined with room number and guest name/phone for the
  /// Bookings screen (upcoming reservations + in-house guests).
  Future<List<Map<String, dynamic>>> activeBookingsDetailed() async {
    final rows = await _client
        .from('booking')
        .select(
          'id, guest_id, room_id, check_in, check_out, actual_check_in_at, actual_check_out_at, '
          'shifted_from_room_id, shift_note, adults, children, '
          'rate, advance, source, status, '
          'room!booking_room_id_fkey(number), guest!inner(name, phone)',
        )
        .inFilter('status', ['booked', 'checked-in'])
        .order('check_in');
    return rows.cast<Map<String, dynamic>>();
  }

  /// Most recent closed check-outs with room + guest details, newest first.
  /// Backs the Bookings screen's "Recently checked out" section so a mistaken
  /// check-out can be reopened and its folio edited again.
  Future<List<Map<String, dynamic>>> recentCheckouts({int limit = 12}) async {
    final rows = await _client
        .from('folio')
        .select(
          'id, closed_at, '
          'booking!inner(id, guest_id, room_id, check_in, check_out, adults, '
          'children, rate, advance, source, status, '
          'room!booking_room_id_fkey(number), guest!inner(name, phone))',
        )
        .eq('status', 'closed')
        .order('closed_at', ascending: false)
        .limit(limit * 3);
    final out = <Map<String, dynamic>>[];
    for (final row in rows) {
      final booking = row['booking'];
      if (booking is! Map) continue;
      final b = Map<String, dynamic>.from(booking);
      if ((b['status'] ?? '').toString() != 'checked-out') continue;
      b['folio_id'] = row['id'];
      b['closed_at'] = row['closed_at'];
      out.add(b);
      if (out.length >= limit) break;
    }
    return out;
  }

  Future<Booking> createBooking(Booking booking) async {
    // The no_overlap_per_room exclusion constraint rejects double bookings.
    final row = await _client
        .from('booking')
        .insert({
          ...booking.toInsert(),
          'created_by': _client.auth.currentUser?.id,
        })
        .select()
        .single();
    return Booking.fromJson(row);
  }

  Future<void> setRoomStatus(String roomId, String status) =>
      _client.from('room').update({'status': status}).eq('id', roomId);

  /// Block a room (out of service) or unblock it. Blocking stores the reason;
  /// unblocking restores availability and clears the reason.
  Future<void> setRoomBlocked(
    String roomId, {
    required bool blocked,
    String? reason,
  }) => _client.from('room').update({
    'status': blocked ? 'blocked' : 'available',
    'blocked_reason': blocked && reason != null && reason.trim().isNotEmpty
        ? reason.trim()
        : null,
  }).eq('id', roomId);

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

  /// True when a room has any booking history. Postgres will not delete a
  /// room referenced by a booking, so the UI checks first and explains why
  /// instead of showing a raw foreign-key error.
  Future<bool> roomHasBookings(String roomId) async {
    final rows = await _client
        .from('booking')
        .select('id')
        .eq('room_id', roomId)
        .limit(1);
    return rows.isNotEmpty;
  }

  /// Delete a room (admin). Only rooms with no booking history can be deleted.
  Future<void> deleteRoom(String roomId) =>
      _client.from('room').delete().eq('id', roomId);

  /// Edit a room's identity (admin). Status/rate are changed separately from
  /// the room menu; duplicate numbers are rejected by the DB unique constraint.
  Future<void> updateRoom(
    String roomId, {
    required String number,
    required String categoryId,
    required int floor,
  }) => _client
      .from('room')
      .update({
        'number': number.trim(),
        'category_id': categoryId,
        'floor': floor,
      })
      .eq('id', roomId);

  /// Turn a raw Supabase/PostgREST error into an actionable message for the
  /// rooms admin screen (RLS policy missing, booking history, duplicate room).
  static String friendlyRoomError(Object error) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('row-level security') ||
        msg.contains('permission denied') ||
        msg.contains('policy') && msg.contains('delete')) {
      return 'Supabase is blocking the delete. Run security_fixes.sql once '
          'in the SQL editor to enable the admin DELETE policy.';
    }
    if (msg.contains('foreign key') || msg.contains('still referenced')) {
      return 'This room has booking history and cannot be deleted. Edit its '
          'number/floor instead, or archive it in Supabase.';
    }
    if (msg.contains('duplicate') || msg.contains('unique')) {
      return 'Another room already uses that number.';
    }
    return error.toString();
  }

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

  Future<void> updateBookingStay(
    String bookingId, {
    DateTime? checkIn,
    DateTime? checkOut,
    DateTime? actualCheckInAt,
    bool clearActualCheckInAt = false,
    DateTime? actualCheckOutAt,
    bool clearActualCheckOutAt = false,
  }) async {
    final fields = <String, dynamic>{};
    if (checkIn != null) fields['check_in'] = _dateIso(checkIn);
    if (checkOut != null) fields['check_out'] = _dateIso(checkOut);
    if (actualCheckInAt != null) {
      fields['actual_check_in_at'] = actualCheckInAt.toUtc().toIso8601String();
    } else if (clearActualCheckInAt) {
      fields['actual_check_in_at'] = null;
    }
    if (actualCheckOutAt != null) {
      fields['actual_check_out_at'] = actualCheckOutAt.toUtc().toIso8601String();
    } else if (clearActualCheckOutAt) {
      fields['actual_check_out_at'] = null;
    }
    if (fields.isEmpty) return;
    await _client.from('booking').update(fields).eq('id', bookingId);
  }

  Future<void> shiftBookingRoom(
    String bookingId, {
    required String toRoomId,
    String? reason,
    String markOldRoom = 'available',
  }) async {
    await _client.rpc('shift_booking_room', params: {
      'p_booking_id': bookingId,
      'p_to_room_id': toRoomId,
      'p_reason': reason,
      'p_mark_old_room': markOldRoom,
    });
  }

  Future<void> deleteBookingEntry(String bookingId) async {
    await _client.rpc('delete_booking_entry', params: {'p_booking_id': bookingId});
  }

  /// Undo a mistaken check-out: booking -> checked-in, room -> occupied and
  /// the folio -> open (editable again). Refuses when another active booking
  /// already occupies the room or overlaps these dates, so the DB exclusion
  /// constraint can never be bypassed by reopening an old stay.
  /// Returns the reopened folio id.
  Future<String> reopenBooking(String bookingId) async {
    final booking = await _client
        .from('booking')
        .select('id, status, room_id, check_in, check_out')
        .eq('id', bookingId)
        .single();
    if (booking['status'] != 'checked-out') {
      throw Exception('Only a checked-out stay can be reopened');
    }
    final roomId = booking['room_id'] as String;
    final checkIn = DateTime.parse('${booking['check_in']}');
    final checkOut = DateTime.parse('${booking['check_out']}');
    final room = await _client
        .from('room')
        .select('number, status')
        .eq('id', roomId)
        .single();
    final roomNumber = room['number'] ?? '';
    final checkedInElsewhere = await _client
        .from('booking')
        .select('id')
        .eq('room_id', roomId)
        .eq('status', 'checked-in')
        .neq('id', bookingId)
        .limit(1);
    if (checkedInElsewhere.isNotEmpty) {
      throw Exception(
        'Room $roomNumber is currently occupied by another guest',
      );
    }
    final conflict = await _client
        .from('booking')
        .select('id, check_in, check_out, status')
        .eq('room_id', roomId)
        .inFilter('status', ['booked', 'checked-in'])
        .neq('id', bookingId)
        .lt('check_in', _dateIso(checkOut))
        .gt('check_out', _dateIso(checkIn))
        .order('check_in')
        .limit(1);
    if (conflict.isNotEmpty) {
      final c = conflict.first;
      throw Exception(
        'Room $roomNumber already has another booking '
        '(${c['check_in']} → ${c['check_out']}) for these dates',
      );
    }
    final previousRoomStatus = (room['status'] ?? 'cleaning').toString();
    final originalFolio = await _client
        .from('folio')
        .select('id, status, closed_at')
        .eq('booking_id', bookingId)
        .maybeSingle();
    var bookingChanged = false;
    try {
      await _client
          .from('booking')
          .update({'status': 'checked-in'})
          .eq('id', bookingId);
      bookingChanged = true;
      await setRoomStatus(roomId, 'occupied');
      if (originalFolio != null) {
        final folioId = originalFolio['id'] as String;
        await _client
            .from('folio')
            .update({'status': 'open', 'closed_at': null})
            .eq('id', folioId);
        return folioId;
      }
      final folio = await openFolio(bookingId);
      return folio.id;
    } catch (e) {
      if (bookingChanged) {
        try {
          await _client
              .from('booking')
              .update({'status': 'checked-out'})
              .eq('id', bookingId);
        } catch (_) {}
        try {
          await setRoomStatus(roomId, previousRoomStatus);
        } catch (_) {}
        if (originalFolio != null) {
          try {
            await _client
                .from('folio')
                .update({
                  'status': originalFolio['status'],
                  'closed_at': originalFolio['closed_at'],
                })
                .eq('id', originalFolio['id'] as String);
          } catch (_) {}
        }
      }
      rethrow;
    }
  }

  /// Check-in flow: booking -> checked-in, room -> occupied, folio opened,
  /// and the amount collected at check-in (default: booking advance) is posted
  /// as the first payment with the chosen method (idempotent).
  Future<void> checkInBooking(
    String bookingId, {
    DateTime? actualCheckInAt,
    double? amountAtCheckIn,
    String paymentMethod = 'cash',
  }) async {
    final row = await _client
        .from('booking')
        .select()
        .eq('id', bookingId)
        .single();
    final update = <String, dynamic>{'status': 'checked-in'};
    if (actualCheckInAt != null) {
      update['actual_check_in_at'] = actualCheckInAt.toUtc().toIso8601String();
    }
    await _client
        .from('booking')
        .update(update)
        .eq('id', bookingId);
    await setRoomStatus(row['room_id'] as String, 'occupied');
    var folio = await folioForBooking(bookingId);
    folio ??= await openFolio(bookingId);
    final collected = amountAtCheckIn ??
        (row['advance'] as num?)?.toDouble() ??
        0;
    final method = paymentMethod.toLowerCase();
    if (collected > 0) {
      final existing = await _client
          .from('payment')
          .select('id')
          .eq('folio_id', folio.id)
          .limit(1);
      if (existing.isEmpty) {
        await addPayment(
          folioId: folio.id,
          amount: collected,
          method: PaymentMethod.all.contains(method) ? method : 'cash',
        );
      }
    }
  }

  /// Earliest active booking for a room ('booked' or 'checked-in'), if any —
  /// the pending stay to check in / open the folio for (earliest check_in,
  /// not a far-future reservation).
  Future<Map<String, dynamic>?> activeBookingForRoom(String roomId) async {
    final row = await _client
        .from('booking')
        .select()
        .eq('room_id', roomId)
        .inFilter('status', ['booked', 'checked-in'])
        .order('check_in')
        .limit(1)
        .maybeSingle();
    return row;
  }

  /// Returns the active booking overlapping [from, to), if any — used both
  /// for the pre-check and to tell the user which dates are already taken.
  Future<Map<String, dynamic>?> roomBookingConflict(
    String roomId,
    DateTime from,
    DateTime to,
  ) async {
    final rows = await _client
        .from('booking')
        .select('id, check_in, check_out, status')
        .eq('room_id', roomId)
        .inFilter('status', ['booked', 'checked-in'])
        .lt('check_in', _dateIso(to))
        .gt('check_out', _dateIso(from))
        .order('check_in')
        .limit(1);
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  /// True when the room already has an active booking overlapping [from, to).
  /// The DB exclusion constraint is the final guard; this gives a clear
  /// message before submit instead of a raw constraint error afterwards.
  Future<bool> roomBookedFor(String roomId, DateTime from, DateTime to) async =>
      await roomBookingConflict(roomId, from, to) != null;

  static String _dateIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // --- admin: property / extras / staff --------------------------------------

  Future<void> updateProperty(Map<String, dynamic> fields) =>
      _client.from('property').update(fields).eq('id', 1);

  Future<void> addExtra({
    required String name,
    required double price,
    String sacCode = '996331',
    double gstRate = 18,
  }) => _client.from('extra_item').insert({
    'name': name,
    'price': price,
    'sac_code': sacCode,
    'gst_rate': gstRate,
  });

  Future<void> deleteExtra(String id) =>
      _client.from('extra_item').delete().eq('id', id);

  Future<List<Map<String, dynamic>>> listStaff() async {
    final rows = await _client
        .from('staff')
        .select('id, name, email, role')
        .order('name');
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
      final msg =
          (body['msg'] ??
                  body['error_description'] ??
                  body['message'] ??
                  'signup failed')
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
    if (m.contains('already registered') ||
        m.contains('already been registered')) {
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
  Future<void> removeStaff(String id) =>
      _client.from('staff').delete().eq('id', id);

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
          'room!booking_room_id_fkey(number), guest!inner(name, phone)',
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
          'room!booking_room_id_fkey(number), guest!inner(name, phone)',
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
          'booking!inner(check_in, check_out, room!booking_room_id_fkey(number), guest!inner(name, phone))',
        )
        .eq('status', 'open');
    if (rows.isEmpty) return [];

    final prop = await property();
    final ids = rows.map((r) => r['id'] as String).toList();
    final chargeRows = await _client
        .from('charge')
        .select('folio_id, amount, gst_rate, sac_code')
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
      // Tax-inclusive balance (same grouping/rounding as the GST invoice),
      // so "outstanding" here matches what the guest actually owes.
      final folioCharges = chargeRows
          .where((r) => r['folio_id'] == id)
          .map(
            (r) => Charge(
              id: '',
              folioId: id,
              type: 'other',
              description: '',
              qty: 1,
              amount: (r['amount'] as num).toDouble(),
              sacCode: (r['sac_code'] ?? '996331').toString(),
              gstRate: ((r['gst_rate'] as num?) ?? 0).toDouble(),
            ),
          )
          .toList();
      out.add(
        OpenFolio(
          id: id,
          bookingId: r['booking_id'] as String,
          roomNumber: (room['number'] ?? '—').toString(),
          guestName: (guest['name'] ?? 'Guest').toString(),
          guestPhone: (guest['phone'] ?? '').toString(),
          checkIn:
              DateTime.tryParse((booking['check_in'] ?? '').toString()) ??
              DateTime.now(),
          checkOut:
              DateTime.tryParse((booking['check_out'] ?? '').toString()) ??
              DateTime.now(),
          charges: sumFor(chargeRows, id),
          tax: InvoiceService.taxFor(
            folioCharges,
            gstApplicable: prop.gstApplicable,
          ),
          payments: sumFor(payRows, id),
        ),
      );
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

  /// Idempotent: returns the booking's existing folio instead of crashing
  /// on the unique booking_id when called twice (retry / check-in race).
  Future<Folio> openFolio(String bookingId) async {
    final row = await _client
        .from('folio')
        .upsert({'booking_id': bookingId}, onConflict: 'booking_id')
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
    fetch: () async =>
        (await _client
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
    fetch: () async =>
        (await _client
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
  }) => _client.from('charge').insert({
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

  Future<Payment> addPayment({
    required String folioId,
    required double amount,
    required String method,
  }) async {
    final receiptNo = await nextReceiptNo();
    final row = await _client
        .from('payment')
        .insert({
          'folio_id': folioId,
          'amount': amount,
          'method': method,
          'receipt_no': receiptNo,
          'received_by': _client.auth.currentUser?.id,
        })
        .select()
        .single();
    return Payment.fromJson(row);
  }

  // --- expenses --------------------------------------------------------------

  Future<List<Expense>> expenses({
    DateTime? from,
    DateTime? to,
    int limit = 200,
  }) async {
    var query = _client.from('expense').select();
    if (from != null) {
      query = query.gte('incurred_at', from.toUtc().toIso8601String());
    }
    if (to != null) {
      query = query.lt('incurred_at', to.toUtc().toIso8601String());
    }
    final rows = await query
        .order('incurred_at', ascending: false)
        .limit(limit);
    return rows.map(Expense.fromJson).toList();
  }

  Future<Expense> addExpense({
    required String category,
    required String description,
    required double amount,
    required String method,
    required DateTime incurredAt,
  }) async {
    final row = await _client
        .from('expense')
        .insert({
          'category': category,
          'description': description,
          'amount': amount,
          'method': method,
          'incurred_at': incurredAt.toIso8601String(),
          'paid_by': _client.auth.currentUser?.id,
        })
        .select()
        .single();
    return Expense.fromJson(row);
  }

  Future<Map<String, double>> expensesByMethodBetween(
    DateTime from,
    DateTime to,
  ) async {
    final rows = await _client
        .from('expense')
        .select('amount, method')
        .gte('incurred_at', from.toUtc().toIso8601String())
        .lt('incurred_at', to.toUtc().toIso8601String());
    final map = <String, double>{};
    for (final r in rows) {
      final m = (r['method'] ?? 'other').toString();
      map[m] = (map[m] ?? 0) + (r['amount'] as num).toDouble();
    }
    return map;
  }

  // --- cash handover to owner ------------------------------------------------

  /// The saved handover for [date], or null when the table is not installed /
  /// nothing has been saved yet. Kept non-fatal so the Day Book can still load.
  Future<CashHandover?> cashHandoverFor(DateTime date) async {
    try {
      final row = await _client
          .from('cash_handover')
          .select()
          .eq('handover_date', _dateIso(date))
          .maybeSingle();
      return row == null ? null : CashHandover.fromJson(row);
    } catch (_) {
      // 12_cash_handover.sql has not been applied yet.
      return null;
    }
  }

  /// Closing cash from the most recent saved handover before [date], if any.
  Future<double?> latestCashClosingBefore(DateTime date) async {
    try {
      final row = await _client
          .from('cash_handover')
          .select('counted_closing')
          .lt('handover_date', _dateIso(date))
          .order('handover_date', ascending: false)
          .limit(1)
          .maybeSingle();
      if (row == null) return null;
      return (row['counted_closing'] as num?)?.toDouble();
    } catch (_) {
      return null;
    }
  }

  /// Create or update the single handover record for [date].
  Future<CashHandover> saveCashHandover({
    required DateTime date,
    required double openingCash,
    required double cashCollected,
    required double cashExpenses,
    required double countedClosing,
    required double handoverAmount,
    required bool gstApplicable,
    String? note,
  }) async {
    final expectedClosing = openingCash + cashCollected - cashExpenses;
    final row = await _client
        .from('cash_handover')
        .upsert({
          'handover_date': _dateIso(date),
          'opening_cash': openingCash,
          'cash_collected': cashCollected,
          'cash_expenses': cashExpenses,
          'expected_closing': expectedClosing,
          'counted_closing': countedClosing,
          'handover_amount': handoverAmount,
          'gst_applicable': gstApplicable,
          'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
          'created_by': _client.auth.currentUser?.id,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'handover_date')
        .select()
        .single();
    return CashHandover.fromJson(row);
  }

  Future<String> nextInvoiceNumber(String fy, String prefix) async {
    final res = await _client.rpc(
      'next_invoice_number',
      params: {'p_fy': fy, 'p_prefix': prefix},
    );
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
    final res = await _client.rpc(
      'post_nightly_room_charges',
      params: {
        'p_date':
            '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}',
      },
    );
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
  }) => _client.from('invoice').insert({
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

  /// The folio's invoice row, or null when none has been issued yet.
  Future<Map<String, dynamic>?> invoiceForFolio(String folioId) async {
    final row = await _client
        .from('invoice')
        .select()
        .eq('folio_id', folioId)
        .maybeSingle();
    return row;
  }

  /// Atomically issue the GST invoice for a folio (single RPC, see
  /// supabase/security_fixes.sql §8): fails when the folio already has an
  /// invoice, allocates the next series number and inserts the row in one
  /// transaction — no burned numbers, no duplicate invoices. Returns the
  /// invoice row (id, number, issued_at, ...). The PDF (which prints the
  /// number) is generated afterwards and attached via [attachInvoicePdf].
  Future<Map<String, dynamic>> issueInvoice({
    required String folioId,
    required String fy,
    required String prefix,
    required double taxable,
    required double cgst,
    required double sgst,
    required double igst,
    required double total,
  }) async {
    final res = await _client.rpc(
      'issue_invoice',
      params: {
        'p_folio_id': folioId,
        'p_fy': fy,
        'p_prefix': prefix,
        'p_taxable': taxable,
        'p_cgst': cgst,
        'p_sgst': sgst,
        'p_igst': igst,
        'p_total': total,
      },
    );
    return res as Map<String, dynamic>;
  }

  /// Attach the uploaded PDF path after generation.
  Future<void> attachInvoicePdf(String invoiceId, String pdfUrl) =>
      _client.from('invoice').update({'pdf_url': pdfUrl}).eq('id', invoiceId);

  Future<String> uploadPrivate(
    String bucket,
    String path,
    Uint8List bytes,
  ) async {
    // upsert: re-uploading to a deterministic path (replacement ID photo /
    // regenerated invoice PDF) must overwrite, not throw "object exists".
    await _client.storage
        .from(bucket)
        .uploadBinary(path, bytes, fileOptions: FileOptions(upsert: true));
    return path;
  }

  Future<String> signedUrl(
    String bucket,
    String path, {
    int expiresIn = 3600,
  }) => _client.storage.from(bucket).createSignedUrl(path, expiresIn);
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
  final double tax;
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
    required this.tax,
    required this.payments,
  });

  /// Tax-inclusive amount still owed.
  double get balance => charges + tax - payments;
  int get nights {
    final i = DateTime.utc(checkIn.year, checkIn.month, checkIn.day);
    final o = DateTime.utc(checkOut.year, checkOut.month, checkOut.day);
    return o.difference(i).inDays;
  }
}
