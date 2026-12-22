import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/models/booking.dart';
import 'package:gphms/services/invoice_service.dart';

Charge _charge({double amount = 1000, double rate = 12}) => Charge(
  id: 'c1',
  folioId: 'f1',
  type: 'room',
  description: 'Room 101',
  qty: 1,
  amount: amount,
  sacCode: '996331',
  gstRate: rate,
);

void main() {
  group('InvoiceService.amountInWords', () {
    test('zero', () {
      expect(InvoiceService.amountInWords(0), 'Zero Rupees Only');
    });

    test('rupees only', () {
      expect(InvoiceService.amountInWords(1), 'One Rupee Only');
      expect(InvoiceService.amountInWords(42), 'Forty Two Rupees Only');
      expect(InvoiceService.amountInWords(100), 'One Hundred Rupees Only');
      expect(
        InvoiceService.amountInWords(234),
        'Two Hundred Thirty Four Rupees Only',
      );
    });

    test('rupees and paise', () {
      expect(
        InvoiceService.amountInWords(1234.5),
        'One Thousand Two Hundred Thirty Four Rupees and Fifty Paise Only',
      );
      expect(InvoiceService.amountInWords(0.75), 'Seventy Five Paise Only');
      expect(InvoiceService.amountInWords(0.01), 'One Paise Only');
    });

    test('Indian grouping — thousand, lakh, crore', () {
      expect(InvoiceService.amountInWords(1000), 'One Thousand Rupees Only');
      expect(InvoiceService.amountInWords(100000), 'One Lakh Rupees Only');
      expect(InvoiceService.amountInWords(10000000), 'One Crore Rupees Only');
      expect(
        InvoiceService.amountInWords(12345678),
        'One Crore Twenty Three Lakh Forty Five Thousand Six Hundred Seventy Eight Rupees Only',
      );
      expect(InvoiceService.amountInWords(1000000), 'Ten Lakh Rupees Only');
    });

    test('negative amounts are prefixed with Minus', () {
      expect(InvoiceService.amountInWords(-50), 'Minus Fifty Rupees Only');
    });

    test('rounds paise to the nearest paisa', () {
      expect(InvoiceService.amountInWords(10.999), 'Eleven Rupees Only');
    });
  });

  group('GST applicable switch', () {
    test('GST on includes CGST/SGST', () {
      final inv = InvoiceService().build(
        number: 'INV-1',
        fy: '2026-27',
        charges: [_charge(amount: 1000, rate: 12)],
        intraState: true,
      );
      expect(inv.taxable, 1000);
      expect(inv.cgst, 60);
      expect(inv.sgst, 60);
      expect(inv.igst, 0);
      expect(inv.total, 1120);
      expect(inv.lines.single.gstRate, 12);
    });

    test('GST off zeroes every rate and tax line', () {
      final inv = InvoiceService().build(
        number: 'INV-2',
        fy: '2026-27',
        charges: [
          _charge(amount: 1000, rate: 12),
          _charge(amount: 500, rate: 5),
        ],
        intraState: false,
        gstApplicable: false,
      );
      expect(inv.taxable, 1500);
      expect(inv.cgst, 0);
      expect(inv.sgst, 0);
      expect(inv.igst, 0);
      expect(inv.total, 1500);
      expect(inv.lines.every((l) => l.gstRate == 0 && l.tax == 0), isTrue);
    });

    test('taxFor respects gstApplicable', () {
      expect(InvoiceService.taxFor([_charge()]), 120);
      expect(InvoiceService.taxFor([_charge()], gstApplicable: false), 0);
    });
  });
}
