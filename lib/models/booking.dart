class Booking {
  final String id;
  final String guestId;
  final String roomId;
  final DateTime checkIn;
  final DateTime checkOut;
  final DateTime? actualCheckInAt;
  final DateTime? actualCheckOutAt;
  final String? shiftedFromRoomId;
  final String? shiftNote;
  final int adults;
  final int children;
  final double rate;
  final double advance;
  final String source; // walk-in | phone | whatsapp | ota | website
  final String status; // booked | checked-in | checked-out | cancelled

  const Booking({
    required this.id,
    required this.guestId,
    required this.roomId,
    required this.checkIn,
    required this.checkOut,
    this.actualCheckInAt,
    this.actualCheckOutAt,
    this.shiftedFromRoomId,
    this.shiftNote,
    required this.adults,
    required this.children,
    required this.rate,
    required this.advance,
    required this.source,
    required this.status,
  });

  /// Whole nights between the calendar dates (time-of-day ignored, so a
  /// 15:00 check-in / 00:00 next-day checkout still counts as 1 night).
  int get nights {
    final i = DateTime.utc(checkIn.year, checkIn.month, checkIn.day);
    final o = DateTime.utc(checkOut.year, checkOut.month, checkOut.day);
    return o.difference(i).inDays;
  }

  factory Booking.fromJson(Map<String, dynamic> json) => Booking(
        id: json['id'] as String,
        guestId: json['guest_id'] as String,
        roomId: json['room_id'] as String,
        checkIn: DateTime.parse(json['check_in'] as String),
        checkOut: DateTime.parse(json['check_out'] as String),
        actualCheckInAt: json['actual_check_in_at'] == null
            ? null
            : DateTime.parse(json['actual_check_in_at'] as String),
        actualCheckOutAt: json['actual_check_out_at'] == null
            ? null
            : DateTime.parse(json['actual_check_out_at'] as String),
        shiftedFromRoomId: json['shifted_from_room_id'] as String?,
        shiftNote: json['shift_note'] as String?,
        adults: json['adults'] as int,
        children: json['children'] as int,
        rate: (json['rate'] as num).toDouble(),
        advance: (json['advance'] as num).toDouble(),
        source: json['source'] as String,
        status: json['status'] as String,
      );

  Map<String, dynamic> toInsert() => {
        'guest_id': guestId,
        'room_id': roomId,
        'check_in': checkIn.toIso8601String().substring(0, 10),
        'check_out': checkOut.toIso8601String().substring(0, 10),
        if (actualCheckInAt != null)
          'actual_check_in_at': actualCheckInAt!.toUtc().toIso8601String(),
        if (actualCheckOutAt != null)
          'actual_check_out_at': actualCheckOutAt!.toUtc().toIso8601String(),
        'adults': adults,
        'children': children,
        'rate': rate,
        'advance': advance,
        'source': source,
        'status': status,
      };
}

class Charge {
  final String id;
  final String folioId;
  final String type; // room | food | laundry | minibar | parking | other
  final String description;
  final int qty;
  final double amount;
  final String sacCode;
  final double gstRate;

  const Charge({
    required this.id,
    required this.folioId,
    required this.type,
    required this.description,
    required this.qty,
    required this.amount,
    required this.sacCode,
    required this.gstRate,
  });

  factory Charge.fromJson(Map<String, dynamic> json) => Charge(
        id: json['id'] as String,
        folioId: json['folio_id'] as String,
        type: json['type'] as String,
        description: json['description'] as String,
        qty: json['qty'] as int,
        amount: (json['amount'] as num).toDouble(),
        sacCode: json['sac_code'] as String,
        gstRate: (json['gst_rate'] as num).toDouble(),
      );
}

class Payment {
  final String id;
  final String folioId;
  final double amount;
  final String method; // cash | card | upi | bank
  final int receiptNo;
  final DateTime paidAt;

  const Payment({
    required this.id,
    required this.folioId,
    required this.amount,
    required this.method,
    required this.receiptNo,
    required this.paidAt,
  });

  factory Payment.fromJson(Map<String, dynamic> json) => Payment(
        id: json['id'] as String,
        folioId: json['folio_id'] as String,
        amount: (json['amount'] as num).toDouble(),
        method: json['method'] as String,
        receiptNo: json['receipt_no'] as int,
        paidAt: DateTime.parse(json['paid_at'] as String),
      );
}

class Folio {
  final String id;
  final String bookingId;
  final DateTime openedAt;
  final DateTime? closedAt;
  final String status; // open | closed

  const Folio({
    required this.id,
    required this.bookingId,
    required this.openedAt,
    this.closedAt,
    required this.status,
  });

  factory Folio.fromJson(Map<String, dynamic> json) => Folio(
        id: json['id'] as String,
        bookingId: json['booking_id'] as String,
        openedAt: DateTime.parse(json['opened_at'] as String),
        closedAt: json['closed_at'] == null
            ? null
            : DateTime.parse(json['closed_at'] as String),
        status: json['status'] as String,
      );
}
