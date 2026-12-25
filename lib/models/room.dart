class RoomCategory {
  final String id;
  final String name;
  final double basePrice;
  final String sacCode;
  final double gstRate;

  const RoomCategory({
    required this.id,
    required this.name,
    required this.basePrice,
    required this.sacCode,
    required this.gstRate,
  });

  factory RoomCategory.fromJson(Map<String, dynamic> json) => RoomCategory(
        id: json['id'] as String,
        name: json['name'] as String,
        basePrice: (json['base_price'] as num).toDouble(),
        sacCode: json['sac_code'] as String,
        gstRate: (json['gst_rate'] as num).toDouble(),
      );
}

class Room {
  final String id;
  final String number;
  final String categoryId;
  final int floor;
  final String status; // available | occupied | cleaning | maintenance | blocked
  final double? priceOverride;
  final String? blockedReason;

  const Room({
    required this.id,
    required this.number,
    required this.categoryId,
    required this.floor,
    required this.status,
    this.priceOverride,
    this.blockedReason,
  });

  bool get isAvailable => status == 'available';

  factory Room.fromJson(Map<String, dynamic> json) => Room(
        id: json['id'] as String,
        number: json['number'] as String,
        categoryId: json['category_id'] as String,
        floor: json['floor'] as int,
        status: json['status'] as String,
        priceOverride: json['price_override'] == null
            ? null
            : (json['price_override'] as num).toDouble(),
        blockedReason: (() {
          final r = json['blocked_reason'] as String?;
          if (r == null) return null;
          final t = r.trim();
          return t.isEmpty ? null : t;
        })(),
      );
}

class ExtraItem {
  final String id;
  final String name;
  final double price;
  final String sacCode;
  final double gstRate;

  const ExtraItem({
    required this.id,
    required this.name,
    required this.price,
    required this.sacCode,
    required this.gstRate,
  });

  factory ExtraItem.fromJson(Map<String, dynamic> json) => ExtraItem(
        id: json['id'] as String,
        name: json['name'] as String,
        price: (json['price'] as num).toDouble(),
        sacCode: json['sac_code'] as String,
        gstRate: (json['gst_rate'] as num).toDouble(),
      );
}
