import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/booking.dart';
import '../models/guest.dart';
import '../models/property.dart';
import '../models/room.dart';
import '../models/staff.dart';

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
    final row = await _client.from('staff').select().eq('id', user.id).maybeSingle();
    return row == null ? null : Staff.fromJson(row);
  }

  // --- property / catalog ---------------------------------------------------

  Future<Property> property() async {
    final row = await _client.from('property').select().eq('id', 1).single();
    return Property.fromJson(row);
  }

  Stream<List<Room>> roomsStream() => _client
      .from('room')
      .stream(primaryKey: ['id'])
      .order('number')
      .map((rows) => rows.map(Room.fromJson).toList());

  Future<List<RoomCategory>> roomCategories() async {
    final rows = await _client.from('room_category').select().order('base_price');
    return rows.map(RoomCategory.fromJson).toList();
  }

  Future<List<ExtraItem>> extraItems() async {
    final rows = await _client.from('extra_item').select().order('name');
    return rows.map(ExtraItem.fromJson).toList();
  }

  /// Realtime catalog streams (room_category / extra_item are in the
  /// supabase_realtime publication), so additions on other devices appear
  /// without an app restart.
  Stream<List<RoomCategory>> roomCategoriesStream() => _client
      .from('room_category')
      .stream(primaryKey: ['id'])
      .order('base_price')
      .map((rows) => rows.map(RoomCategory.fromJson).toList());

  Stream<List<ExtraItem>> extraItemsStream() => _client
      .from('extra_item')
      .stream(primaryKey: ['id'])
      .order('name')
      .map((rows) => rows.map(ExtraItem.fromJson).toList());

  Future<void> updateInvoicePrefix(String prefix) => _client
      .from('property')
      .update({'invoice_prefix': prefix})
      .eq('id', 1);

  // --- guests ---------------------------------------------------------------

  /// Throws Exception('not found') when no guest has this phone; other
  /// errors (network/RLS) propagate distinctly so callers don't mistake a
  /// failure for "new guest" and create a duplicate. Takes the earliest
  /// match so legacy duplicate phones never crash the lookup.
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

  Future<void> setGuestStateCode(String guestId, String stateCode) => _client
      .from('guest')
      .update({'state_code': stateCode})
      .eq('id', guestId);

  /// Apply front-desk edits to an existing guest (found by phone) instead of
  /// silently discarding them when the booking is submitted.
  Future<void> updateGuestDetails(
    String guestId, {
    required String name,
    required String? email,
    required String? gstin,
    required String? stateCode,
  }) =>
      _client.from('guest').update({
        'name': name,
        'email': email,
        'gstin': gstin,
        'state_code': stateCode,
      }).eq('id', guestId);

  Future<Guest> createGuest(Guest guest) async {
    final row = await _client.from('guest').insert(guest.toInsert()).select().single();
    return Guest.fromJson(row);
  }

  // --- bookings -------------------------------------------------------------

  Stream<List<Booking>> activeBookingsStream() => _client
      .from('booking')
      .stream(primaryKey: ['id'])
      // Server-side filter: without it every device syncs the whole booking
      // history (checked-out/cancelled stays included) forever.
      .inFilter('status', ['booked', 'checked-in'])
      .order('check_in')
      .map((rows) => rows.map(Booking.fromJson).toList());

  /// True when the room already has an active booking overlapping [from, to).
  /// The DB exclusion constraint is the final guard; this gives a clear
  /// message before submit instead of a raw constraint error afterwards.
  Future<bool> roomBookedFor(String roomId, DateTime from, DateTime to) async {
    final rows = await _client
        .from('booking')
        .select('id')
        .eq('room_id', roomId)
        .inFilter('status', ['booked', 'checked-in'])
        .lt('check_in', _dateIso(to))
        .gt('check_out', _dateIso(from))
        .limit(1);
    return rows.isNotEmpty;
  }

  static String _dateIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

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

  // --- folio ----------------------------------------------------------------

  /// Idempotent: returns the booking's existing folio instead of crashing
  /// on the unique booking_id when called twice (retry / second device).
  Future<Folio> openFolio(String bookingId) async {
    final row = await _client
        .from('folio')
        .upsert({'booking_id': bookingId}, onConflict: 'booking_id')
        .select()
        .single();
    return Folio.fromJson(row);
  }

  /// Check a booking in: open its folio, post any advance already collected
  /// as a payment, mark the booking checked-in and the room occupied.
  /// Each step is idempotent, so retrying after a mid-flow failure is safe
  /// (the advance is posted only when the folio has no payments yet).
  Future<Folio> checkIn(
    String bookingId,
    String roomId, {
    double advance = 0,
    String advanceMethod = 'cash',
  }) async {
    final folio = await openFolio(bookingId);
    if (advance > 0) {
      final existing = await _client
          .from('payment')
          .select('id')
          .eq('folio_id', folio.id)
          .limit(1);
      if (existing.isEmpty) {
        await addPayment(folioId: folio.id, amount: advance, method: advanceMethod);
      }
    }
    await setBookingStatus(bookingId, 'checked-in');
    await setRoomStatus(roomId, 'occupied');
    return folio;
  }

  Future<Folio?> folioForBooking(String bookingId) async {
    final row = await _client
        .from('folio')
        .select()
        .eq('booking_id', bookingId)
        .maybeSingle();
    return row == null ? null : Folio.fromJson(row);
  }

  Stream<List<Charge>> chargesStream(String folioId) => _client
      .from('charge')
      .stream(primaryKey: ['id'])
      .eq('folio_id', folioId)
      .order('posted_at')
      .map((rows) => rows.map(Charge.fromJson).toList());

  Stream<List<Payment>> paymentsStream(String folioId) => _client
      .from('payment')
      .stream(primaryKey: ['id'])
      .eq('folio_id', folioId)
      .order('paid_at')
      .map((rows) => rows.map(Payment.fromJson).toList());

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

  /// receipt_no is allocated by the payment_receipt_seq sequence default
  /// (atomic, unique) — never compute max+1 in the app, which races across
  /// devices and on double-taps.
  Future<void> addPayment({
    required String folioId,
    required double amount,
    required String method,
  }) =>
      _client.from('payment').insert({
        'folio_id': folioId,
        'amount': amount,
        'method': method,
        'received_by': _client.auth.currentUser?.id,
      });

  /// The folio's invoice row, or null when none has been issued yet.
  Future<Map<String, dynamic>?> invoiceForFolio(String folioId) async {
    final row = await _client
        .from('invoice')
        .select()
        .eq('folio_id', folioId)
        .maybeSingle();
    return row;
  }

  /// Atomically issue the GST invoice for a folio (single RPC): fails when
  /// the folio already has an invoice, allocates the next series number and
  /// inserts the row in one transaction — no burned numbers, no duplicates.
  /// Returns the invoice row (id, number, issued_at, ...).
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
    final res = await _client.rpc('issue_invoice', params: {
      'p_folio_id': folioId,
      'p_fy': fy,
      'p_prefix': prefix,
      'p_taxable': taxable,
      'p_cgst': cgst,
      'p_sgst': sgst,
      'p_igst': igst,
      'p_total': total,
    });
    return res as Map<String, dynamic>;
  }

  /// Attach the uploaded PDF path after generation (the PDF prints the
  /// invoice number, so it can only be built once the number exists).
  Future<void> attachInvoicePdf(String invoiceId, String pdfUrl) => _client
      .from('invoice')
      .update({'pdf_url': pdfUrl})
      .eq('id', invoiceId);

  // --- storage (private buckets) -------------------------------------------

  Future<String> uploadPrivate(String bucket, String path, Uint8List bytes) async {
    // upsert: re-uploading to a deterministic path (replacement ID photo /
    // regenerated invoice PDF) must overwrite, not throw "object exists".
    await _client.storage
        .from(bucket)
        .uploadBinary(path, bytes, fileOptions: FileOptions(upsert: true));
    return path;
  }

  Future<String> signedUrl(String bucket, String path, {int expiresIn = 3600}) =>
      _client.storage.from(bucket).createSignedUrl(path, expiresIn);
}
