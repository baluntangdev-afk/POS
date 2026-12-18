import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mobile/core/database/app_database.dart';
import 'package:mobile/core/providers/database_provider.dart';
import 'package:mobile/core/services/clock/app_clock.dart';
import 'package:mobile/features/auth/entities/user_entity.dart';
import 'package:mobile/features/auth/state/auth_notifier.dart';
import 'package:mobile/features/auth/state/auth_providers.dart';
import 'package:mobile/features/auth/state/auth_state.dart';
import 'package:mobile/features/cash_fund/state/cash_fund_notifier.dart';
import 'package:mobile/features/cashier_accounting/daily_report/state/daily_report_notifier.dart';
import 'package:mobile/features/cashier_accounting/x_reading/state/x_reading_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthNotifier extends AuthNotifier {
  final UserEntity user;
  _FakeAuthNotifier(this.user);

  @override
  AuthState build() => AuthAuthenticated(user);
}

/// Inserts a sale plus one payments row per tender, the same shape
/// `SalesDao.insertPendingSale` writes for single and split payments.
Future<void> _sale(
  AppDatabase db,
  int cashierId, {
  required double total,
  required List<({String method, double amount, double received})> tenders,
  String status = 'completed',
}) async {
  final saleId = await db.salesDao.insertSale(SalesTableCompanion.insert(
    total: total,
    type: 'dine_in',
    cashierId: cashierId,
    status: status,
    createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
  ));
  for (final t in tenders) {
    await db.salesDao.insertPayment(PaymentsTableCompanion.insert(
      saleId: saleId,
      method: t.method,
      amount: t.amount,
      cashReceived: Value(t.received),
      createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
    ));
  }
}

void main() {
  late AppClock appClock;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    appClock = await AppClock.load();
  });

  test('cash fund + split payments: X-Reading and Daily Report agree and are accurate', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final cashierId = await db.into(db.usersTable).insert(
          UsersTableCompanion.insert(name: 'Ana', role: 'cashier', pinHash: 'x'),
        );

    // A: 500 all cash, customer handed over 600 (change 100 is not income).
    await _sale(db, cashierId, total: 500, tenders: [
      (method: 'cash', amount: 500, received: 600),
    ]);
    // B: 300 split, 100 cash + 200 GCash.
    await _sale(db, cashierId, total: 300, tenders: [
      (method: 'cash', amount: 100, received: 100),
      (method: 'GCash', amount: 200, received: 200),
    ]);
    // C: 400 all GCash.
    await _sale(db, cashierId, total: 400, tenders: [
      (method: 'GCash', amount: 400, received: 400),
    ]);
    // D: voided, must be ignored everywhere.
    await _sale(db, cashierId, total: 999, status: 'voided', tenders: [
      (method: 'cash', amount: 999, received: 999),
    ]);

    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      appClockProvider.overrideWithValue(appClock),
      authNotifierProvider
          .overrideWith(() => _FakeAuthNotifier(UserEntity(id: cashierId, name: 'Ana', role: 'cashier'))),
    ]);
    addTearDown(() {
      container.dispose();
      db.close();
    });

    // No fund declared yet.
    expect(await container.read(cashFundProvider.future), isNull);
    await db.cashierAccountingDao.openCashFund(
      cashierId: cashierId,
      amount: 1000,
      openedAt: DateTime.now().subtract(const Duration(minutes: 10)),
    );
    container.invalidate(cashFundProvider);
    expect((await container.read(cashFundProvider.future))!.amount, 1000);
    // A mistyped count can be corrected while the fund is open.
    await container.read(cashFundProvider.notifier).correct(1100);
    expect((await container.read(cashFundProvider.future))!.amount, 1100);
    await container.read(cashFundProvider.notifier).correct(1000);
    // A second open fund for the same cashier is refused.
    expect(
      () => db.cashierAccountingDao.openCashFund(cashierId: cashierId, amount: 5),
      throwsStateError,
    );

    final x = await container.read(xReadingProvider.future);
    expect(x.totalSales, 1200); // 500 + 300 + 400
    expect(x.transactionCount, 3); // split sale counted once
    expect(x.voidedCount, 1);
    final byMethod = {for (final p in x.paymentBreakdown) p.method: p.total};
    expect(byMethod['cash'], 600); // 500 + 100, change excluded
    expect(byMethod['GCash'], 600); // 200 + 400
    expect(byMethod.values.fold(0.0, (a, b) => a + b), x.totalSales);
    expect(x.cashCollected, 600);
    expect(x.startingCash, 1000);
    expect(x.expectedCashInDrawer, 1600);

    final d = await container.read(dailyReportProvider.future);
    expect(d.grossSales, 1200);
    expect(d.transactionCount, 3);
    expect(d.cashSalesTotal, 600);
    expect(d.cashSalesCount, 2); // sale A and the cash part of B
    expect(d.cashLedger.fold(0.0, (s, e) => s + e.amount), 600);
    expect(d.startingCash, 1000);
    expect(d.expectedCashInDrawer, 1600);

    // Closing the X-Reading stores the fund but keeps it open for the shift.
    await container.read(xReadingProvider.notifier).close();
    final xHistory = await db.cashierAccountingDao.getXReadingHistory(limit: 5, offset: 0);
    expect(xHistory.single.startingCash, 1000);
    expect(xHistory.single.totalSales, 1200);
    expect(await db.cashierAccountingDao.getOpenCashFund(cashierId), isNotNull);

    // A later X in the same shift: its own totals cover only the new sale, but
    // the drawer still holds the 600 taken earlier. New cash sale of 150.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final laterId = await db.salesDao.insertSale(SalesTableCompanion.insert(
      total: 150,
      type: 'dine_in',
      cashierId: cashierId,
      status: 'completed',
      createdAt: DateTime.now(),
    ));
    await db.salesDao.insertPayment(PaymentsTableCompanion.insert(
      saleId: laterId,
      method: 'cash',
      amount: 150,
      cashReceived: const Value(150),
      createdAt: DateTime.now(),
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    container.invalidate(xReadingProvider);
    final x2 = await container.read(xReadingProvider.future);
    expect(x2.totalSales, 150);
    expect(x2.cashCollected, 150);
    expect(x2.startingCash, 1000);
    expect(x2.shiftCashSales, 750); // whole shift: 600 earlier + 150
    expect(x2.expectedCashInDrawer, 1750);

    // 100 cash handed back on sale A leaves the drawer.
    await db.salesDao.insertRefund(RefundsTableCompanion.insert(
      saleId: 1,
      reason: 'wrong item',
      total: 100,
      createdAt: DateTime.now(),
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Daily Report covers the whole shift: fund 1000 + 750 cash - 100 refund.
    container.invalidate(dailyReportProvider);
    final d2 = await container.read(dailyReportProvider.future);
    expect(d2.grossSales, 1350);
    expect(d2.cashSalesTotal, 750);
    expect(d2.shiftCashSales, 750);
    expect(d2.cashRefunds, 100);
    expect(d2.expectedCashInDrawer, 1650);

    // Closing the Daily Report stores the fund and ends it.
    await container.read(dailyReportProvider.notifier).close();
    final dHistory = await db.cashierAccountingDao.getDailyReportHistory(limit: 5, offset: 0);
    expect(dHistory.single.startingCash, 1000);
    expect(dHistory.single.cashSalesTotal, 750);
    expect(dHistory.single.shiftCashSales, 750);
    expect(dHistory.single.cashRefunds, 100);
    expect(await db.cashierAccountingDao.getOpenCashFund(cashierId), isNull);

    // Next shift declares a new fund.
    container.invalidate(cashFundProvider);
    expect(await container.read(cashFundProvider.future), isNull);
    await container.read(cashFundProvider.notifier).open(250);
    expect((await container.read(cashFundProvider.future))!.amount, 250);
  });

  test('a shift with a cash fund but no sales can still be closed', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final cashierId = await db.into(db.usersTable).insert(
          UsersTableCompanion.insert(name: 'Ben', role: 'cashier', pinHash: 'x'),
        );
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      appClockProvider.overrideWithValue(appClock),
      authNotifierProvider
          .overrideWith(() => _FakeAuthNotifier(UserEntity(id: cashierId, name: 'Ben', role: 'cashier'))),
    ]);
    addTearDown(() {
      container.dispose();
      db.close();
    });

    await db.cashierAccountingDao.openCashFund(
      cashierId: cashierId,
      amount: 500,
      openedAt: DateTime.now().subtract(const Duration(minutes: 1)),
    );

    final d = await container.read(dailyReportProvider.future);
    expect(d.transactionCount, 0);
    expect(d.hasOpenCashFund, isTrue);
    expect(d.expectedCashInDrawer, 500);

    await container.read(dailyReportProvider.notifier).close();
    final history = await db.cashierAccountingDao.getDailyReportHistory(limit: 5, offset: 0);
    expect(history.single.startingCash, 500);
    expect(await db.cashierAccountingDao.getOpenCashFund(cashierId), isNull);
  });
}