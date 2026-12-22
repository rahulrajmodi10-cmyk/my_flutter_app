class Property {
  final String name;
  final String legalName;
  final String address;
  final String phone;
  final String gstin;
  final String stateCode;
  final String stateName;
  final String invoicePrefix;
  final String checkInTime;
  final String checkOutTime;
  final bool gstApplicable;

  const Property({
    required this.name,
    required this.legalName,
    required this.address,
    required this.phone,
    required this.gstin,
    required this.stateCode,
    required this.stateName,
    required this.invoicePrefix,
    required this.checkInTime,
    required this.checkOutTime,
    this.gstApplicable = true,
  });

  factory Property.fromJson(Map<String, dynamic> json) => Property(
    name: json['name'] as String,
    legalName: json['legal_name'] as String,
    address: json['address'] as String,
    phone: json['phone'] as String,
    gstin: json['gstin'] as String,
    stateCode: json['state_code'] as String,
    stateName: json['state_name'] as String,
    invoicePrefix: json['invoice_prefix'] as String,
    checkInTime: (json['check_in_time'] as String).substring(0, 5),
    checkOutTime: (json['check_out_time'] as String).substring(0, 5),
    gstApplicable: (json['gst_applicable'] as bool?) ?? true,
  );
}
