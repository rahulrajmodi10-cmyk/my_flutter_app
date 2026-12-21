import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/models/day_book.dart';
import 'package:gphms/models/property.dart';
import 'package:gphms/services/day_book_report_service.dart';

DayBookEntry _entry({
  required String method,
  required double amount,
  int? receiptNo,
  bool isExpense = false,
}) =>
    DayBookEntry(
      id: 'id-$method-$amount',
      title: isExpense ? 'Expense' : 'Receipt',
      subtitle: 'Room 1 · Guest',
      method: method,
      amount: amount,
      at: DateTime(2026, 12, 21, 10),
      reference: receiptNo == null ? '-' : '#$receiptNo',
      receiptNo: receiptNo,
      isExpense: isExpense,
    );

void main() {
  final date = DateTime(2026, 12, 21);

  test('day book totals group by payment mode and compute net', () {
    final data = DayBookData.build(
      date: date,
      receipts: [
        _entry(method: 'cash', amount: 1000, receiptNo: 1),
        _entry(method: 'upi', amount: 500, receiptNo: 2),
        _entry(method: 'cash', amount: 250, receiptNo: 3),
      ],
      expenseEntries: [
        _entry(method: 'cash', amount: 200, isExpense: true),
        _entry(method: 'bank', amount: 300, isExpense: true),
      ],
      arrivals: 2,
      departures: 1,
      inHouse: 8,
      chargesPosted: 3,
      chargesAmount: 4500,
    );

    expect(data.totals.collectionTotal, 1750);
    expect(data.totals.expenseTotal, 500);
    expect(data.totals.net, 1250);
    expect(data.totals.cashCollected, 1250);
    expect(data.totals.cashSpent, 200);
    expect(data.totals.cashMovement, 1050);
    expect(data.totals.netFor('cash'), 1050);
    expect(data.reconciled, isTrue);
  });

  test('auto reconciliation flags duplicate receipts and ledger mismatch', () {
    final data = DayBookData.build(
      date: date,
      receipts: [
        _entry(method: 'cash', amount: 100, receiptNo: 7),
        _entry(method: 'cash', amount: 100, receiptNo: 7),
      ],
      expenseEntries: const [],
      arrivals: 0,
      departures: 0,
      inHouse: 0,
      chargesPosted: 0,
      chargesAmount: 0,
      declaredCollection: 250,
    );

    expect(data.reconciled, isFalse);
    expect(data.issues, contains('Duplicate receipt number #7'));
    expect(
      data.issues.any((i) => i.startsWith('Collection mismatch:')),
      isTrue,
    );
  });

  test('unknown methods and non-positive amounts are surfaced', () {
    final data = DayBookData.build(
      date: date,
      receipts: [
        _entry(method: 'cheque', amount: 10, receiptNo: 1),
        _entry(method: 'cash', amount: -5, receiptNo: 2),
      ],
      expenseEntries: const [],
      arrivals: 0,
      departures: 0,
      inHouse: 0,
      chargesPosted: 0,
      chargesAmount: 0,
    );

    expect(data.issues.length, 2);
    expect(data.issues.any((i) => i.contains('Unknown payment method')), isTrue);
    expect(data.issues.any((i) => i.contains('non-positive amount')), isTrue);
  });

  test('daily closing report PDF is generated from day book data', () async {
    final data = DayBookData.build(
      date: date,
      receipts: [_entry(method: 'upi', amount: 1200, receiptNo: 11)],
      expenseEntries: [_entry(method: 'cash', amount: 150, isExpense: true)],
      arrivals: 1,
      departures: 0,
      inHouse: 6,
      chargesPosted: 2,
      chargesAmount: 3000,
    );
    final property = Property(
      name: 'Golden Palace',
      legalName: 'Golden Palace Hotel',
      address: 'Main Road, Raipur',
      phone: '9000000000',
      gstin: '22AAAAA0000A1Z5',
      stateCode: '22',
      stateName: 'Chhattisgarh',
      invoicePrefix: 'GP',
      checkInTime: '12:00',
      checkOutTime: '11:00',
    );

    final bytes = await DayBookReportService().build(
      property: property,
      data: data,
      use24: false,
    );

    expect(bytes.isNotEmpty, isTrue);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
