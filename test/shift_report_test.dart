import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/models/day_book.dart';
import 'package:gphms/services/shift_report_service.dart';

void main() {
  test('default shift covers the current 12-hour day or night window', () {
    final day = ShiftReportService.defaultShiftStart(DateTime(2026, 12, 28, 14));
    expect(day, DateTime(2026, 12, 28, 8));
    expect(ShiftReportService.shiftEnd(day), DateTime(2026, 12, 28, 20));

    final night = ShiftReportService.defaultShiftStart(
      DateTime(2026, 12, 28, 22),
    );
    expect(night, DateTime(2026, 12, 28, 20));
    expect(ShiftReportService.shiftEnd(night), DateTime(2026, 12, 29, 8));

    final early = ShiftReportService.defaultShiftStart(
      DateTime(2026, 12, 28, 3),
    );
    expect(early, DateTime(2026, 12, 27, 20));
    expect(ShiftReportService.shiftEnd(early), DateTime(2026, 12, 28, 8));
  });

  test('actual check-in / check-out timestamps override date-only defaults', () {
    const exact = {
      'check_in': '2026-12-28',
      'check_out': '2026-12-29',
      'actual_check_in_at': '2026-12-28T10:15:00.000Z',
      'actual_check_out_at': '2026-12-29T06:45:00.000Z',
    };
    final arrival = ShiftReportService.effectiveArrival(exact).toUtc();
    final departure = ShiftReportService.effectiveDeparture(exact).toUtc();
    expect(arrival.month, 12);
    expect(arrival.day, 28);
    expect(arrival.hour, 10);
    expect(arrival.minute, 15);
    expect(departure.day, 29);
    expect(departure.hour, 6);
    expect(departure.minute, 45);

    const dateOnly = {
      'check_in': '2026-12-28',
      'check_out': '2026-12-29',
      'actual_check_in_at': null,
      'actual_check_out_at': null,
    };
    expect(ShiftReportService.effectiveArrival(dateOnly).hour, 14);
    expect(ShiftReportService.effectiveDeparture(dateOnly).hour, 12);
  });

  test('older editable time columns work as fallback', () {
    const exact = {
      'check_in': '2026-12-28',
      'check_out': '2026-12-29',
      'check_in_time': '2026-12-28T09:30:00.000Z',
      'check_out_time': '2026-12-29T11:15:00.000Z',
    };
    expect(ShiftReportService.effectiveArrival(exact).toUtc().hour, 9);
    expect(ShiftReportService.effectiveDeparture(exact).toUtc().hour, 11);
  });

  test('shift report computes expected closing from cash movement', () {
    final book = DayBookData.build(
      date: DateTime(2026, 12, 28),
      receipts: const [],
      expenseEntries: const [],
      arrivals: 2,
      departures: 1,
      inHouse: 9,
      chargesPosted: 3,
      chargesAmount: 7500,
      declaredCollection: 0,
      declaredExpense: 0,
      suggestedOpeningCash: 10000,
      openingAt: DateTime(2026, 12, 28, 8),
      closingAt: DateTime(2026, 12, 28, 20),
    );
    final data = ShiftReportData(
      from: book.openingAt!,
      to: book.closingAt!,
      dayBook: book,
      occupiedRooms: 9,
      totalRooms: 32,
    );
    expect(data.openingCash, 10000);
    expect(data.expectedClosing, 10000);
    expect(data.closingCash, 10000);
  });
}
