import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/providers/database_provider.dart';
import '../../../../core/services/clock/app_clock.dart';
import '../../../auth/state/auth_providers.dart';
import '../../../auth/state/auth_state.dart';
import '../../../reports/entities/report_data.dart';
import '../../../reports/online_orders_ledger_builder.dart';
import '../entities/x_reading_data.dart';

class XReadingNotifier extends AsyncNotifier<XReadingData> {
  @override
  Future<XReadingData> build() => _load();

  int get _currentUserId {
    final authState = ref.watch(authNotifierProvider);
    if (authState is! AuthAuthenticated) {
      throw StateError('X-Reading requires a logged-in cashier');
    }
    return authState.user.id;
  }

  String get _currentUserName {
    final authState = ref.watch(authNotifierProvider);
    if (authState is! AuthAuthenticated) {
      throw StateError('X-Reading requires a logged-in cashier');
    }
    return authState.user.name;
  }

  Future<XReadingData> _load() async {
    final db = ref.watch(databaseProvider);
    final cashierId = _currentUserId;
    final cashierName = _currentUserName;

    final storeInfo = await db.storeInfoDao.getStoreInfo();
    final storeId = (storeInfo?.storeId.isNotEmpty ?? false) ? storeInfo!.storeId : null;

    // Lower bound for "unreported since" — may be a synthetic epoch/last-close
    // boundary with no transaction actually at that time, so it's only used
    // to scope the queries below, never shown directly to the user.
    final queryStart = await db.cashierAccountingDao.getXReadingPeriodStart(cashierId);
    final periodEnd = ref.watch(appClockProvider).now();
    final periodStart = await db.salesDao
        .getEarliestTransactionDateForCashier(queryStart, periodEnd, cashierId, storeId: storeId);

    final totalSales = await db.salesDao
        .getTotalSalesForDateRangeAndCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final transactionCount = await db.salesDao
        .getTransactionCountForDateRangeAndCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final statusCounts = await db.salesDao
        .getStatusCountsForDateRangeAndCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final paymentRows = await db.salesDao
        .getPaymentBreakdownForCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final topProductRows = await db.salesDao
        .getTopProductsForCashier(queryStart, periodEnd, cashierId, limit: 5, storeId: storeId);
    final discounts = await db.salesDao
        .getDiscountBreakdownForCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final vatBreakdown = await db.salesDao
        .getVatBreakdownForCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final saleStats = await db.salesDao
        .getSaleStatsForCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final cashSales = await db.salesDao
        .getCashSalesForDateRangeAndCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final paymentLedgers = await db.salesDao
        .getPaymentLedgerForCashier(queryStart, periodEnd, cashierId, storeId: storeId);
    final cashFund = await db.cashierAccountingDao.getOpenCashFund(cashierId);
    final shiftCash = await db.salesDao.getShiftCashForCashier(
        cashFund?.openedAt ?? queryStart, periodEnd, cashierId, storeId: storeId);

    // Paid QR / Cartivo orders in the same window. Not sales on this device,
    // so they only get their own section and touch none of the totals.
    final onlineOrders = await loadOnlineOrdersLedger(
      db,
      storeId: storeId,
      from: queryStart,
      to: periodEnd,
    );

    final totalPaid = paymentRows.fold(0.0, (s, r) => s + (r['total'] as double? ?? 0));
    final paymentBreakdown = paymentRows.map((r) {
      final amt = r['total'] as double? ?? 0;
      return PaymentBreakdown(
        method: r['method'] as String,
        total: amt,
        percentage: totalPaid > 0 ? (amt / totalPaid * 100) : 0,
      );
    }).toList();

    final topProducts = topProductRows.map((r) => TopProductData(
          name: r['name'] as String,
          quantity: r['qty'] as int? ?? 0,
          total: r['amount'] as double? ?? 0,
        )).toList();

    return XReadingData(
      id: null,
      cashierName: cashierName,
      periodStart: periodStart,
      periodEnd: periodEnd,
      generatedAt: ref.watch(appClockProvider).now(),
      totalSales: totalSales,
      transactionCount: transactionCount,
      voidedCount: statusCounts.voided,
      refundedCount: statusCounts.refunded,
      paymentBreakdown: paymentBreakdown,
      topProducts: topProducts,
      paymentLedgers: paymentLedgers,
      discounts: discounts,
      totalDiscounts: discounts.fold(0.0, (s, d) => s + d.amount),
      vatableSales: vatBreakdown.vatableSales,
      vatAmount: vatBreakdown.vatAmount,
      vatExemptSales: vatBreakdown.vatExemptSales,
      averageSale: saleStats.average,
      highestSale: saleStats.highest,
      lowestSale: saleStats.lowest,
      cashCollected: cashSales.total,
      startingCash: cashFund?.amount ?? 0,
      shiftCashSales: shiftCash.cashSales,
      cashRefunds: shiftCash.cashRefunds,
      onlineOrders: onlineOrders,
    );
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_load);
  }

  Future<void> close() async {
    final data = state.value;
    if (data == null) {
      throw StateError('Cannot close X-Reading before it has loaded');
    }
    if (data.id != null) {
      throw StateError('Cannot close an already-closed X-Reading');
    }
    final periodStart = data.periodStart;
    if (periodStart == null) {
      throw StateError('Cannot close X-Reading with no transactions');
    }

    final db = ref.read(databaseProvider);
    final cashierId = _currentUserId;

    final paymentBreakdownJson = jsonEncode(data.paymentBreakdown
        .map((p) => {'method': p.method, 'total': p.total, 'percentage': p.percentage})
        .toList());
    final topProductsJson = jsonEncode(data.topProducts
        .map((p) => {'name': p.name, 'quantity': p.quantity, 'total': p.total})
        .toList());
    final discountsJson =
        jsonEncode(data.discounts.map((d) => {'name': d.name, 'amount': d.amount}).toList());
    final paymentLedgersJson = PaymentLedger.encodeList(data.paymentLedgers);

    await db.cashierAccountingDao.closeXReading(
      cashierId: cashierId,
      cashierName: data.cashierName,
      periodStart: periodStart,
      periodEnd: data.periodEnd,
      totalSales: data.totalSales,
      transactionCount: data.transactionCount,
      voidedCount: data.voidedCount,
      refundedCount: data.refundedCount,
      paymentBreakdownJson: paymentBreakdownJson,
      topProductsJson: topProductsJson,
      discountsJson: discountsJson,
      totalDiscounts: data.totalDiscounts,
      vatableSales: data.vatableSales,
      vatAmount: data.vatAmount,
      vatExemptSales: data.vatExemptSales,
      averageSale: data.averageSale,
      highestSale: data.highestSale,
      lowestSale: data.lowestSale,
      cashCollected: data.cashCollected,
      paymentLedgersJson: paymentLedgersJson,
      generatedAt: ref.read(appClockProvider).now(),
      startingCash: data.startingCash,
      shiftCashSales: data.shiftCashSales,
      cashRefunds: data.cashRefunds,
      onlineOrdersJson: OnlineOrdersLedger.encode(data.onlineOrders),
    );

    ref.invalidate(xReadingHistoryProvider);

    state = const AsyncValue.loading();
    state = await AsyncValue.guard(_load);
  }
}

final xReadingProvider =
    AsyncNotifierProvider<XReadingNotifier, XReadingData>(XReadingNotifier.new);

final xReadingHistoryRowProvider =
    FutureProvider.family<XReadingsTableData?, int>((ref, id) async {
  final db = ref.watch(databaseProvider);
  final authState = ref.watch(authNotifierProvider);
  final user = authState is AuthAuthenticated ? authState.user : null;
  final row = await db.cashierAccountingDao.getXReadingById(id);
  if (row == null) return null;
  if (user != null && !user.isAdminOrSupervisor && row.cashierId != user.id) return null;
  return row;
});

final xReadingHistoryProvider = FutureProvider<List<XReadingsTableData>>((ref) {
  final db = ref.watch(databaseProvider);
  final authState = ref.watch(authNotifierProvider);
  final user = authState is AuthAuthenticated ? authState.user : null;
  final cashierId = (user == null || user.isAdminOrSupervisor) ? null : user.id;
  return db.cashierAccountingDao.getXReadingHistory(limit: 50, offset: 0, cashierId: cashierId);
});
