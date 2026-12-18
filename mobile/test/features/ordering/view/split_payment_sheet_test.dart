import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/database/app_database.dart';
import 'package:mobile/features/ordering/entities/sale_payment.dart';
import 'package:mobile/features/ordering/view/split_payment_sheet.dart';

void main() {
  testWidgets('half cash + rest GCash: each tender is entered once on a single dialog', (tester) async {
    List<SalePayment>? result;
    const methods = [
      PaymentMethodsTableData(id: 1, label: 'Cash', sortOrder: 0),
      PaymentMethodsTableData(id: 2, label: 'GCash', sortOrder: 1),
    ];

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async =>
                  result = await showSplitPaymentSheet(context, total: 300, methods: methods),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Cash: type the amount once; "Add" completes the tender straight away.
    await tester.tap(find.widgetWithText(OutlinedButton, 'Cash'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '300.00').first, '150');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    // No second "how much" screen: back on the split sheet with 150 left.
    expect(find.text('Split Payment'), findsOneWidget);
    expect(find.textContaining('Cash received'), findsOneWidget); // the tile detail
    expect(find.text('Cash · PHP 150.00'), findsOneWidget);

    // GCash: amount defaults to the remaining 150, plus a reference.
    await tester.tap(find.widgetWithText(OutlinedButton, 'GCash'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithLabel('Reference number'), 'REF-1');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm Payment'), findsOneWidget);
    await tester.tap(find.text('Confirm Payment'));
    await tester.pumpAndSettle();

    expect(result, hasLength(2));
    expect(result![0].method, 'cash');
    expect(result![0].amountPaid, 150);
    expect(result![0].cashReceived, 150);
    expect(result![1].method, 'GCash');
    expect(result![1].amountPaid, 150);
    expect(result![1].reference, 'REF-1');
  });
}

extension on CommonFinders {
  Finder widgetWithLabel(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
}
