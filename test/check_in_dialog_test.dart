import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/widgets/check_in_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> openDialog(
    WidgetTester tester,
    void Function(CheckInDetails?) onResult, {
    double initialAmount = 0,
    String initialMethod = 'cash',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder:
                (ctx) => FilledButton(
                  onPressed: () async {
                    onResult(
                      await showCheckInDialog(
                        ctx,
                        use24: false,
                        guestName: 'Ravi Kumar',
                        roomNumber: '101',
                        initialTime: DateTime(2026, 12, 30, 17, 30),
                        initialAmount: initialAmount,
                        initialMethod: initialMethod,
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('check-in dialog offers Cash and UPI and returns chosen method', (
    tester,
  ) async {
    CheckInDetails? result;
    await openDialog(tester, (r) => result = r, initialAmount: 500);

    expect(
      find.text('Check in Ravi Kumar to Room 101? A folio will be opened.'),
      findsOneWidget,
    );
    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('UPI'), findsOneWidget);
    expect(find.text('30-12-2026 05:30 PM'), findsOneWidget);

    await tester.tap(find.text('UPI'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Amount collected now (₹)'),
      '1200',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    final details = result!;
    expect(details.method, 'upi');
    expect(details.amount, 1200);
    expect(details.actualCheckInAt, DateTime(2026, 12, 30, 17, 30));
  });

  testWidgets('blank amount means no payment and defaults to cash', (
    tester,
  ) async {
    CheckInDetails? result;
    await openDialog(tester, (r) => result = r);

    await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    final details = result!;
    expect(details.amount, 0);
    expect(details.method, 'cash');
  });
}
