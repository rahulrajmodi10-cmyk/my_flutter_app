/// A computed GST invoice for a folio.
class GstInvoice {
  final String number;
  final String fy;

  /// When the invoice was issued (from the DB row) — the PDF must show this
  /// date, not the regeneration date.
  final DateTime issuedAt;
  final double taxable;
  final double cgst;
  final double sgst;
  final double igst;
  final double total;
  final List<InvoiceLine> lines;

  const GstInvoice({
    required this.number,
    required this.fy,
    required this.issuedAt,
    required this.taxable,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.total,
    required this.lines,
  });
}

class InvoiceLine {
  final String description;
  final String sacCode;
  final double gstRate;
  final double taxable;
  final double tax;

  const InvoiceLine({
    required this.description,
    required this.sacCode,
    required this.gstRate,
    required this.taxable,
    required this.tax,
  });
}
