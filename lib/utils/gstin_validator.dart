/// GSTIN format + check-digit validation (official GSTN algorithm).
///
/// A GSTIN is 15 characters:
///   1-2   state code      (e.g. `22` = Chhattisgarh)
///   3-12  PAN             (5 letters, 4 digits, 1 letter)
///   13    entity number   (1 digit, usually 1)
///   14    entity type     (`Z` for most companies)
///   15    check digit     (computed from the first 14 characters)
///
/// The check digit is computed by iterating the first 14 characters in
/// reverse with an alternating factor of 2 / 1, summing the digits of each
/// product, then taking `(36 - total % 36) % 36` as an index into the
/// charset below.
library;

class GstinValidator {
  static const String charset = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';

  /// GST state code -> name (used for intra-state vs inter-state GST).
  static const Map<String, String> stateNames = {
    '01': 'Jammu & Kashmir',
    '02': 'Himachal Pradesh',
    '03': 'Punjab',
    '04': 'Chandigarh',
    '05': 'Uttarakhand',
    '06': 'Haryana',
    '07': 'Delhi',
    '08': 'Rajasthan',
    '09': 'Uttar Pradesh',
    '10': 'Bihar',
    '11': 'Sikkim',
    '12': 'Arunachal Pradesh',
    '13': 'Nagaland',
    '14': 'Manipur',
    '15': 'Mizoram',
    '16': 'Tripura',
    '17': 'Meghalaya',
    '18': 'Assam',
    '19': 'West Bengal',
    '20': 'Jharkhand',
    '21': 'Odisha',
    '22': 'Chhattisgarh',
    '23': 'Madhya Pradesh',
    '24': 'Gujarat',
    '26': 'Dadra & Nagar Haveli and Daman & Diu',
    '27': 'Maharashtra',
    '29': 'Karnataka',
    '30': 'Goa',
    '31': 'Lakshadweep',
    '32': 'Kerala',
    '33': 'Tamil Nadu',
    '34': 'Puducherry',
    '35': 'Andaman & Nicobar Islands',
    '36': 'Telangana',
    '37': 'Andhra Pradesh',
    '38': 'Ladakh',
    '97': 'Other Territory',
  };

  /// The check digit for the first 14 characters of a GSTIN.
  /// Returns `null` if any character is outside the charset.
  static String? checkDigit(String first14) {
    if (first14.length != 14) return null;
    var factor = 2;
    var total = 0;
    for (final ch in first14.split('').reversed) {
      final v = charset.indexOf(ch);
      if (v < 0) return null;
      var addend = factor * v;
      factor = (factor == 2) ? 1 : 2;
      total += (addend ~/ 36) + (addend % 36);
    }
    return charset[(36 - total % 36) % 36];
  }

  /// The state code (first 2 characters) of a GSTIN, or `null`.
  static String? stateCode(String gstin) {
    final g = gstin.trim().toUpperCase();
    if (g.length < 2) return null;
    return g.substring(0, 2);
  }

  /// The state name for a GSTIN, or `null` if the code is unknown.
  static String? stateName(String gstin) {
    final code = stateCode(gstin);
    if (code == null) return null;
    return stateNames[code];
  }

  /// True when the GSTIN is structurally valid *and* the check digit matches.
  static bool isValid(String gstin) {
    final g = gstin.trim().toUpperCase();
    if (g.length != 15) return false;
    // First two characters must be a known state code.
    if (!stateNames.containsKey(g.substring(0, 2))) return false;
    // Characters 3-12 must be a PAN: 5 letters, 4 digits, 1 letter.
    final pan = g.substring(2, 12);
    if (!RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(pan)) return false;
    // Character 13 is the entity number (a digit), 14 the entity type (a letter).
    if (!RegExp(r'^[0-9][A-Z]$').hasMatch(g.substring(12, 14))) return false;
    final expected = checkDigit(g.substring(0, 14));
    return expected != null && expected == g[14];
  }

  /// A human-readable reason why the GSTIN is invalid, or `null` if it is valid.
  static String? describeProblem(String gstin) {
    final g = gstin.trim().toUpperCase();
    if (g.isEmpty) return 'GSTIN is required';
    if (g.length != 15) {
      return 'GSTIN must be exactly 15 characters (got ${g.length})';
    }
    if (!stateNames.containsKey(g.substring(0, 2))) {
      return 'Unknown GST state code "${g.substring(0, 2)}"';
    }
    final pan = g.substring(2, 12);
    if (!RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(pan)) {
      return 'Invalid PAN "$pan" (expected 5 letters, 4 digits, 1 letter)';
    }
    if (!RegExp(r'^[0-9][A-Z]$').hasMatch(g.substring(12, 14))) {
      return 'Invalid entity number/type "${g.substring(12, 14)}"';
    }
    final expected = checkDigit(g.substring(0, 14));
    if (expected != null && expected != g[14]) {
      return 'Invalid check digit — expected "$expected", got "${g[14]}"';
    }
    return null;
  }
}
