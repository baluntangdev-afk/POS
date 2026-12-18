import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/providers/database_provider.dart';
import '../../../../core/services/clock/app_clock.dart';
import '../../../auth/state/auth_providers.dart';
import '../../../cash_fund/state/cash_fund_notifier.dart';
import '../../../auth/state/auth_state.dart';
import '../../../reports/entities/report_data.dart';
import '../entities/daily_report_data.dart';

class DailyReportNotifier extends AsyncNotifier<DailyReportData> {
  @override
  Future<DailyReportData> build() => _load();

  int get _currentUserId {
    final authState = ref.watch(authNotifierProvider);
    if (authState is! AuthAuthenticated) {
      throw StateError('Daily Report requires a logged-in cashier');
    }
    return authState.user.id;
  }

  String get _currentUserName {
    final authState = ref.watch(authNotifierProvider);
    if (authState is! AuthAuthenticated) {
      throw StateError('Daily Report requires a logged-in cashier');
    }
    return authState.user.name;
  }

  Future<DailyReportData> _load() async {
    final db = ref.watch(databaseProvider);
    final cashierId = _currentUserId;
    final cashierName = _currentUserName;

    final storeInfo = await db.storeInfoDao.getStoreInfo();
    final storeId = (storeInfo?.storeId.isNotEmpty ?? false) ? storeInfo!.storeId : null;

    // Lower bound for "unreported since" — may be a synthetic epoch/last-close
    // boundary with no transaction actually at that time, so it's only used
    // to scope the queries below, never shown directly to the user.
    final queryStart = await db.cashierAccountingDao.getDailyReportPeriodStart(cashierId);
    final periodEnd = ref.watch(appClockProvider).now();
    final periodStart = await db.salesDao
        .getEarliestTransactionDateForCashier(queryStart, periodEnd, cashierId, storeId: storeId);

    final grossSales = await db.salesDao
        .getTotalSalesForDateRangeAndCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final transactionCount = await db.salesDao
        .getTransactionCountForDateRangeAndCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final totalQtySold = await db.salesDao
        .getTotalQtySoldForDateRangeAndCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final cashSales = await db.salesDao
        .getCashSalesForDateRangeAndCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final topProductRows = await db.salesDao
        .getTopProductsForCashier(queryStart, periodEnd, cashierId, limit: 1000, storeId: storeId);
    final ledgerRows = await db.salesDao
        .getCashLedgerEntriesForCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final vatBreakdown = await db.salesDao
        .getVatBreakdownForCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final cashFund = await db.cashierAccountingDao.getOpenCashFund(cashierId);
    final shiftCash = await db.salesDao.getShiftCashForCashier(
        cashFund?.openedAt ?? queryStart, periodEnd, cashierId, storeId: storeId);

    final vatableSales = vatBreakdown.vatableSales;
    final vatAmount = vatBreakdown.vatAmount;
    final vatExemptSales = vatBreakdown.vatExemptSales;
    final netOfTax = grossSales - vatAmount;

    final salesByProduct = topProductRows
        .map((r) => TopProductData(
              name: r['name'] as String,
              quantity: r['qty'] as int? ?? 0,
              total: r['amount'] as double? ?? 0,
            ))
        .toList();

    final cashLedger = ledgerRows
        .map((r) => CashLedgerEntry(time: r.time, reference: r.reference, amount: r.amount))
        .toList();

    return DailyReportData(
      id: null,
      cashierName: cashierName,
      periodStart: periodStart,
      periodEnd: periodEnd,
      generatedAt: ref.watch(appClockProvider).now(),
      grossSales: grossSales,
      vatableSales: vatableSales,
      vatAmount: vatAmount,
      vatExemptSales: vatExemptSales,
      netOfTax: netOfTax,
      transactionCount: transactionCount,
      totalQtySold: totalQtySold,
      cashSalesTotal: cashSales.total,
      cashSalesCount: cashSales.count,
      salesByProduct: salesByProduct,
      cashLedger: cashLedger,
      startingCash: cashFund?.amount ?? 0,
      shiftCashSales: shiftCash.cashSales,
      cashRefunds: shiftCash.cashRefunds,
      hasOpenCashFund: cashFund != null,
    );
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_load);
  }

  Future<void> close() async {
    final data = state.value;
    if (data == null) {
      throw StateError('Cannot close Daily Report before it has loaded');
    }
    if (data.id != null) {
      throw StateError('Cannot close an already-closed Daily Report');
    }
    final db = ref.read(databaseProvider);
    final cashierId = _currentUserId;

    // A shift with a cash fund but no sales can still be closed, so the fund
    // doesn't stay open into the next shift.
    var periodStart = data.periodStart;
    if (periodStart == null && data.hasOpenCashFund) {
      periodStart = (await db.cashierAccountingDao.getOpenCashFund(cashierId))?.openedAt;
    }
    if (periodStart == null) {
      throw StateError('Cannot close Daily Report with no transactions');
    }

    final salesByProductJson = jsonEncode(data.salesByProduct
        .map((p) => {'name': p.name, 'quantity': p.quantity, 'total': p.total})
        .toList());
    final cashLedgerJson = jsonEncode(data.cashLedger
        .map((e) => {
              'time': e.time.toIso8601String(),
              'reference': e.reference,
              'amount': e.amount,
            })
        .toList());

    await db.cashierAccountingDao.closeDailyReport(
      cashierId: cashierId,
      cashierName: data.cashierName,
      periodStart: periodStart,
      periodEnd: data.periodEnd,
      grossSales: data.grossSales,
      vatableSales: data.vatableSales,
      vatAmount: data.vatAmount,
      vatExemptSales: data.vatExemptSales,
      netOfTax: data.netOfTax,
      transactionCount: data.transactionCount,
      totalQtySold: data.totalQtySold,
      cashSalesTotal: data.cashSalesTotal,
      cashSalesCount: data.cashSalesCount,
      salesByProductJson: salesByProductJson,
      cashLedgerJson: cashLedgerJson,
      generatedAt: ref.read(appClockProvider).now(),
      startingCash: data.startingCash,
      shiftCashSales: data.shiftCashSales,
      cashRefunds: data.cashRefunds,
    );

    ref.invalidate(dailyReportHistoryProvider);
    // The shift's cash fund ended with this report; ordering will ask for a new one.
    ref.invalidate(cashFundProvider);
    ref.invalidate(openCashDrawersProvider);

    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_load);
  }
}

final dailyReportProvider =
    AsyncNotifierProvider<DailyReportNotifier, DailyReportData>(DailyReportNotifier.new);

final dailyReportHistoryRowProvider =
    FutureProvider.family<DailyReportsTableData?, int>((ref, id) async {
  final db = ref.watch(databaseProvider);
  final authState = ref.watch(authNotifierProvider);
  final user = authState is AuthAuthenticated ? authState.user : null;
  final row = await db.cashierAccountingDao.getDailyReportById(id);
  if (row == null) return null;
  if (user != null && !user.isAdminOrSupervisor && row.cashierId != user.id) return null;
  return row;
});

final dailyReportHistoryProvider = FutureProvider<List<DailyReportsTableData>>((ref) {
  final db = ref.watch(databaseProvider);
  final authState = ref.watch(authNotifierProvider);
  final user = authState is AuthAuthenticated ? authState.user : null;
  final cashierId = (user == null || user.isAdminOrSupervisor) ? null : user.id;
  return db.cashierAccountingDao.getDailyReportHistory(limit: 50, offset: 0, cashierId: cashierId);
});
