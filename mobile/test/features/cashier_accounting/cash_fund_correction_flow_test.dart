import 'package:bcrypt/bcrypt.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mobile/core/database/app_database.dart';
import 'package:mobile/core/providers/database_provider.dart';
import 'package:mobile/core/services/clock/app_clock.dart';
import 'package:mobile/features/auth/state/auth_providers.dart';
import 'package:mobile/features/cashier_accounting/view/cashier_accounting_hub_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppClock appClock;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    appClock = await AppClock.load();
  });

  testWidgets('a cashier needs a supervisor PIN to correct the cash fund', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final cashierId = await db.into(db.usersTable).insert(UsersTableCompanion.insert(
          name: 'Ana',
          role: 'cashier',
          pinHash: BCrypt.hashpw('1111', BCrypt.gensalt()),
        ));
    await db.into(db.usersTable).insert(UsersTableCompanion.insert(
          name: 'Sam',
          role: 'supervisor',
          pinHash: BCrypt.hashpw('2222', BCrypt.gensalt()),
        ));
    await db.cashierAccountingDao.openCashFund(
      cashierId: cashierId,
      amount: 500,
      openedAt: DateTime.now().subtract(const Duration(hours: 1)),
    );

    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      appClockProvider.overrideWithValue(appClock),
    ]);
    addTearDown(container.dispose);
    expect(await container.read(authNotifierProvider.notifier).login(cashierId, '1111'), isTrue);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: CashierAccountingHubScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('PHP 500.00 since'), findsOneWidget);

    Future<void> startCorrection() async {
      await tester.tap(find.text('Correct'));
      await tester.pumpAndSettle();
      expect(find.text('Authorize cash fund correction'), findsOneWidget);
    }

    // Wrong PIN is refused and nothing changes.
    await startCorrection();
    await tester.tap(find.text('Authorizer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sam (supervisor)').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '9999');
    await tester.tap(find.text('Authorize'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid PIN or insufficient permissions'), findsOneWidget);
    expect(find.text('Correct cash fund'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await db.cashierAccountingDao.getOpenCashFund(cashierId))!.amount, 500);

    // Right PIN opens the correction dialog, prefilled with the current amount.
    await startCorrection();
    await tester.tap(find.text('Authorizer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sam (supervisor)').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '2222');
    await tester.tap(find.text('Authorize'));
    await tester.pumpAndSettle();
    expect(find.text('Correct cash fund'), findsOneWidget);
    expect(find.widgetWithText(TextField, '500.00'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '750');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect((await db.cashierAccountingDao.getOpenCashFund(cashierId))!.amount, 750);
    expect(find.textContaining('PHP 750.00 since'), findsOneWidget);
  });
}
