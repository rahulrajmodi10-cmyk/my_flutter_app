import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/models/cash_handover.dart';
import 'package:gphms/models/day_book.dart';
import 'package:gphms/models/property.dart';
import 'package:gphms/services/day_book_report_service.dart';

DayBookEntry _entry({
  required String method,
  required double amount,
  int? receiptNo,
  bool isExpense = false,
}) => DayBookEntry(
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
    expect(
      data.issues.any((i) => i.contains('Unknown payment method')),
      isTrue,
    );
    expect(data.issues.any((i) => i.contains('non-positive amount')), isTrue);
  });

  test('report window and first/last activity times are exposed', () {
    final data = DayBookData.build(
      date: date,
      receipts: [
        DayBookEntry(
          id: 'r1',
          title: 'Receipt',
          subtitle: 'Room 1',
          method: 'cash',
          amount: 100,
          at: DateTime(2026, 12, 21, 8, 15),
          reference: '#1',
          receiptNo: 1,
          isExpense: false,
        ),
        DayBookEntry(
          id: 'r2',
          title: 'Receipt',
          subtitle: 'Room 2',
          method: 'upi',
          amount: 200,
          at: DateTime(2026, 12, 21, 19, 45),
          reference: '#2',
          receiptNo: 2,
          isExpense: false,
        ),
      ],
      expenseEntries: const [],
      arrivals: 0,
      departures: 0,
      inHouse: 0,
      chargesPosted: 0,
      chargesAmount: 0,
      openingAt: DateTime(2026, 12, 21, 8),
      closingAt: DateTime(2026, 12, 21, 20),
    );
    expect(data.openingAt, DateTime(2026, 12, 21, 8));
    expect(data.closingAt, DateTime(2026, 12, 21, 20));
    expect(data.firstActivity, DateTime(2026, 12, 21, 8, 15));
    expect(data.lastActivity, DateTime(2026, 12, 21, 19, 45));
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

  test('cash handover parses and drives the report PDF', () async {
    final handover = CashHandover.fromJson({
      'id': 'h1',
      'handover_date': '2026-12-21',
      'opening_cash': 5000,
      'cash_collected': 1250,
      'cash_expenses': 200,
      'expected_closing': 6050,
      'counted_closing': 6000,
      'handover_amount': 6000,
      'gst_applicable': false,
      'note': 'Owner collected at 10 PM',
      'updated_at': '2026-12-21T16:30:00Z',
    });
    expect(handover.openingCash, 5000);
    expect(handover.expectedClosing, 6050);
    expect(handover.handoverAmount, 6000);
    expect(handover.gstApplicable, isFalse);
    expect(handover.note, 'Owner collected at 10 PM');

    final data = DayBookData.build(
      date: date,
      receipts: [_entry(method: 'cash', amount: 1250, receiptNo: 11)],
      expenseEntries: [_entry(method: 'cash', amount: 200, isExpense: true)],
      arrivals: 1,
      departures: 0,
      inHouse: 6,
      chargesPosted: 2,
      chargesAmount: 3000,
      cashHandover: handover,
      suggestedOpeningCash: 5000,
      gstApplicable: false,
    );
    expect(data.cashHandover?.countedClosing, 6000);
    expect(data.gstApplicable, isFalse);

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
      gstApplicable: false,
    );
    final bytes = await DayBookReportService().build(
      property: property,
      data: data,
      use24: true,
    );
    expect(bytes.isNotEmpty, isTrue);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('Property gstApplicable defaults to true when column is absent', () {
    final json = {
      'name': 'Golden Palace',
      'legal_name': 'Golden Palace Hotel',
      'address': 'Main Road',
      'phone': '9000000000',
      'gstin': '22AAAAA0000A1Z5',
      'state_code': '22',
      'state_name': 'Chhattisgarh',
      'invoice_prefix': 'GP',
      'check_in_time': '12:00:00',
      'check_out_time': '11:00:00',
    };
    expect(Property.fromJson(json).gstApplicable, isTrue);
    expect(
      Property.fromJson({...json, 'gst_applicable': false}).gstApplicable,
      isFalse,
    );
  });
}
