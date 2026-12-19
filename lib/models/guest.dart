class Guest {
  final String id;
  final String name;
  final String phone;
  final String? email;
  final String? address;
  final String? stateCode;
  final String? gstin; // B2B guests
  final String? idType; // aadhaar | pan | voter | passport | dl | other
  final String? idNumberMasked; // e.g. 'XXXX XXXX 1234' — never full number
  final String? idImageUrl; // private bucket path
  final String? photoUrl; // private bucket path
  final DateTime? consentAt;

  const Guest({
    required this.id,
    required this.name,
    required this.phone,
    this.email,
    this.address,
    this.stateCode,
    this.gstin,
    this.idType,
    this.idNumberMasked,
    this.idImageUrl,
    this.photoUrl,
    this.consentAt,
  });

  /// Always store/display only the last 4 characters of an ID number.
  /// Manual entry on the booking form can contain a full Aadhaar/PAN —
  /// this is the single choke point (insert in [toInsert], parse in
  /// [Guest.fromJson]) that keeps `id_number_masked` masked for every
  /// screen (guest list/detail, invoice PDF) regardless of the source.
  static String maskIdNumber(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\s-]'), '');
    if (cleaned.length <= 4) return 'XXXX';
    return 'XXXX ${cleaned.substring(cleaned.length - 4)}';
  }

  factory Guest.fromJson(Map<String, dynamic> json) => Guest(
        id: json['id'] as String,
        name: json['name'] as String,
        phone: json['phone'] as String,
        email: json['email'] as String?,
        address: json['address'] as String?,
        stateCode: json['state_code'] as String?,
        gstin: json['gstin'] as String?,
        idType: json['id_type'] as String?,
        idNumberMasked: json['id_number_masked'] == null
            ? null
            : maskIdNumber(json['id_number_masked'] as String),
        idImageUrl: json['id_image_url'] as String?,
        photoUrl: json['photo_url'] as String?,
        consentAt: json['consent_at'] == null
            ? null
            : DateTime.parse(json['consent_at'] as String),
      );

  Map<String, dynamic> toInsert() => {
        'name': name,
        'phone': phone,
        'email': email,
        'address': address,
        'state_code': stateCode,
        'gstin': gstin,
        'id_type': idType,
        'id_number_masked': (idNumberMasked == null || idNumberMasked!.trim().isEmpty)
            ? null
            : maskIdNumber(idNumberMasked!),
        'id_image_url': idImageUrl,
        'photo_url': photoUrl,
        // toUtc(): Postgres stores timestamptz in UTC; a naive local ISO
        // string would be stored shifted by the device offset (e.g. +5:30).
        'consent_at': consentAt?.toUtc().toIso8601String(),
      };
}
