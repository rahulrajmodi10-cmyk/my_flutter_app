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

  // --- bookings -------------------------------------------------------------

  Stream<List<Booking>> activeBookingsStream() => _client
      .from('booking')
      .stream(primaryKey: ['id'])
      .order('check_in')
      .map((rows) => rows
          .map(Booking.fromJson)
          .where((b) => b.status == 'booked' || b.status == 'checked-in')
          .toList());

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
    final rows = await _client.from('staff').select('name, email, role').order('name');
    return rows.cast<Map<String, dynamic>>();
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

  Future<int> nextReceiptNo() async {
    final row = await _client
        .from('payment')
        .select('receipt_no')
        .order('receipt_no', ascending: false)
        .limit(1)
        .maybeSingle();
    return (row == null ? 0 : row['receipt_no'] as int) + 1;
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
