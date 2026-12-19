// Pure-logic tests (no Supabase needed): booking calendar math and the GST
// invoice calculations. Widget tests against a fake backend are still TODO —
// the app requires Supabase credentials (--dart-define) to pump screens.
import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/models/booking.dart';
import 'package:gphms/services/invoice_service.dart';
import 'package:gphms/services/id_scan_service.dart';

void main() {
  group('Booking.nights (calendar dates, time-of-day ignored)', () {
    Booking booking(DateTime inD, DateTime outD) => Booking(
          id: 'b1',
          guestId: 'g1',
          roomId: 'r1',
          checkIn: inD,
          checkOut: outD,
          adults: 2,
          children: 0,
          rate: 1500,
          advance: 0,
          source: 'walk-in',
          status: 'booked',
        );

    test('15:00 check-in to midnight next day is 1 night', () {
      expect(booking(DateTime(2026, 12, 19, 15), DateTime(2026, 12, 20)).nights, 1);
    });

    test('three calendar days is 3 nights regardless of times', () {
      expect(
          booking(DateTime(2026, 12, 19, 23, 59), DateTime(2026, 12, 22, 0, 1))
              .nights,
          3);
    });
  });

  group('InvoiceService.fyOf', () {
    test('April starts the new FY', () {
      expect(InvoiceService.fyOf(DateTime(2026, 4, 1)), '2026-27');
      expect(InvoiceService.fyOf(DateTime(2026, 3, 31)), '2025-26');
      expect(InvoiceService.fyOf(DateTime(2027, 1, 15)), '2026-27');
    });
  });

  group('InvoiceService.build GST math', () {
    Charge charge(double amount, double rate) => Charge(
          id: 'c1',
          folioId: 'f1',
          type: 'other',
          description: 'Misc',
          qty: 1,
          amount: amount,
          sacCode: '996331',
          gstRate: rate,
        );

    test('CGST + SGST always sums to the tax total (no paise drift)', () {
      final inv = InvoiceService().build(
        number: 'INV-1',
        fy: '2026-27',
        issuedAt: DateTime(2026, 12, 19),
        charges: [charge(10.10, 5)],
        intraState: true,
      );
      // 5% of 10.10 = 0.505 -> tax 0.51; split must be 0.26 + 0.25, not 0.26+0.26.
      expect(inv.cgst + inv.sgst, closeTo(0.51, 1e-9));
      expect(inv.total, closeTo(10.61, 1e-9));
      expect(inv.igst, 0);
    });

    test('inter-state bills IGST only', () {
      final inv = InvoiceService().build(
        number: 'INV-2',
        fy: '2026-27',
        issuedAt: DateTime(2026, 12, 19),
        charges: [charge(1000, 12)],
        intraState: false,
      );
      expect(inv.igst, closeTo(120, 1e-9));
      expect(inv.cgst + inv.sgst, 0);
      expect(inv.total, closeTo(1120, 1e-9));
    });

    test('tax is rounded per group, not per charge', () {
      // Two Rs10.10 @5%: per-charge rounding gives 1.02, grouped gives 1.01.
      final charges = [charge(10.10, 5), charge(10.10, 5)];
      expect(InvoiceService.taxFor(charges), closeTo(1.01, 1e-9));
      expect(InvoiceService.taxFor(const []), 0);
    });

    test('empty charge list is rejected (no Rs0 invoices)', () {
      expect(
        () => InvoiceService().build(
          number: 'INV-3',
          fy: '2026-27',
          issuedAt: DateTime(2026, 12, 19),
          charges: const [],
          intraState: true,
        ),
        throwsArgumentError,
      );
    });
  });

  group('InvoiceService.amountInWords (Indian system)', () {
    // Title-case wording (see also test/invoice_service_test.dart).
    test('known values', () {
      expect(InvoiceService.amountInWords(0), 'Zero Rupees Only');
      expect(InvoiceService.amountInWords(1), 'One Rupee Only');
      expect(InvoiceService.amountInWords(0.50), 'Fifty Paise Only');
      expect(
        InvoiceService.amountInWords(1234.50),
        'One Thousand Two Hundred Thirty Four Rupees and Fifty Paise Only',
      );
      expect(InvoiceService.amountInWords(100000), 'One Lakh Rupees Only');
      expect(InvoiceService.amountInWords(10000000), 'One Crore Rupees Only');
      expect(InvoiceService.amountInWords(101), 'One Hundred One Rupees Only');
    });
  });

  group('IdScanService.parse name extraction', () {
    test('name comes from a line of the original OCR text', () {
      // With the old flattened single-line text this name was always null.
      final parsed = IdScanService().parse('RAMESH KUMAR\nABCDE1234F');
      expect(parsed, isNotNull);
      expect(parsed!.type, 'pan');
      expect(parsed.masked, 'XXXX 234F'); // last 4 of ABCDE1234F
      expect(parsed.name, 'RAMESH KUMAR');
    });

    test('aadhaar is stored masked to the last 4 digits', () {
      final parsed = IdScanService().parse('SURESH PATEL\n1234 5678 9012');
      expect(parsed!.type, 'aadhaar');
      expect(parsed.masked, 'XXXX XXXX 9012');
      expect(parsed.number.length, 12); // in-memory only, never persisted
    });
  });
}
