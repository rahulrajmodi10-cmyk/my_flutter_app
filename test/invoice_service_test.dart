import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/services/invoice_service.dart';

void main() {
  group('InvoiceService.amountInWords', () {
    test('zero', () {
      expect(InvoiceService.amountInWords(0), 'Zero Rupees Only');
    });

    test('rupees only', () {
      expect(InvoiceService.amountInWords(1), 'One Rupee Only');
      expect(InvoiceService.amountInWords(42), 'Forty Two Rupees Only');
      expect(InvoiceService.amountInWords(100), 'One Hundred Rupees Only');
      expect(InvoiceService.amountInWords(234), 'Two Hundred Thirty Four Rupees Only');
    });

    test('rupees and paise', () {
      expect(InvoiceService.amountInWords(1234.5),
          'One Thousand Two Hundred Thirty Four Rupees and Fifty Paise Only');
      expect(InvoiceService.amountInWords(0.75), 'Seventy Five Paise Only');
      expect(InvoiceService.amountInWords(0.01), 'One Paise Only');
    });

    test('Indian grouping — thousand, lakh, crore', () {
      expect(InvoiceService.amountInWords(1000), 'One Thousand Rupees Only');
      expect(InvoiceService.amountInWords(100000),
          'One Lakh Rupees Only');
      expect(InvoiceService.amountInWords(10000000),
          'One Crore Rupees Only');
      expect(InvoiceService.amountInWords(12345678),
          'One Crore Twenty Three Lakh Forty Five Thousand Six Hundred Seventy Eight Rupees Only');
      expect(InvoiceService.amountInWords(1000000),
          'Ten Lakh Rupees Only');
    });

    test('negative amounts are prefixed with Minus', () {
      expect(InvoiceService.amountInWords(-50), 'Minus Fifty Rupees Only');
    });

    test('rounds paise to the nearest paisa', () {
      expect(InvoiceService.amountInWords(10.999), 'Eleven Rupees Only');
    });
  });
}
