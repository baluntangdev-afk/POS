import 'package:drift/drift.dart';
import '../app_database.dart';
import '../tables/x_readings_table.dart';
import '../tables/daily_reports_table.dart';
import '../tables/z_readings_table.dart';
import '../tables/cashier_cash_funds_table.dart';

part 'cashier_accounting_dao.g.dart';

@DriftAccessor(tables: [XReadingsTable, DailyReportsTable, ZReadingsTable, CashierCashFundsTable])
class CashierAccountingDao extends DatabaseAccessor<AppDatabase> with _$CashierAccountingDaoMixin {
  CashierAccountingDao(super.db);

  static final _epoch = DateTime.utc(1970);

  // ── Cash fund (beginning balance) ──────────────────────────────────────────

  /// The cashier's cash fund that has not been closed by a Daily Report yet.
  /// Cash funds whose shift overlaps `[from, to]`, oldest first, with the
  /// cashier's name.
  Future<List<({CashierCashFundsTableData fund, String cashierName})>> getCashFundsOverlapping(
    DateTime from,
    DateTime to,
  ) async {
    final rows = await customSelect(
      'SELECT f.*, COALESCE(u.name, \'\') AS cashier_name '
      'FROM cashier_cash_funds f LEFT JOIN users u ON u.id = f.cashier_id '
      'WHERE f.opened_at <= ? AND (f.closed_at IS NULL OR f.closed_at >= ?) '
      'ORDER BY f.opened_at',
      variables: [Variable.withDateTime(to), Variable.withDateTime(from)],
      readsFrom: {cashierCashFundsTable},
    ).get();
    return [
      for (final r in rows)
        (
          fund: cashierCashFundsTable.map(r.data),
          cashierName: r.read<String>('cashier_name'),
        ),
    ];
  }

  /// Every cash fund not yet closed by a Daily Report, oldest first, with the
  /// cashier's name.
  Future<List<({CashierCashFundsTableData fund, String cashierName})>> getOpenCashFunds() async {
    final rows = await customSelect(
      'SELECT f.*, COALESCE(u.name, \'\') AS cashier_name '
      'FROM cashier_cash_funds f LEFT JOIN users u ON u.id = f.cashier_id '
      'WHERE f.closed_at IS NULL ORDER BY f.opened_at',
      readsFrom: {cashierCashFundsTable},
    ).get();
    return [
      for (final r in rows)
        (
          fund: cashierCashFundsTable.map(r.data),
          cashierName: r.read<String>('cashier_name'),
        ),
    ];
  }

  /// Fixes the amount of [cashierId]'s open cash fund (a mistyped count).
  /// Throws [StateError] when no fund is open.
  Future<void> correctOpenCashFund({required int cashierId, required double amount}) async {
    final updated = await (update(cashierCashFundsTable)
          ..where((t) => t.cashierId.equals(cashierId) & t.closedAt.isNull()))
        .write(CashierCashFundsTableCompanion(amount: Value(amount)));
    if (updated == 0) throw StateError('No open cash fund to correct.');
  }

  Future<CashierCashFundsTableData?> getOpenCashFund(int cashierId) =>
      (select(cashierCashFundsTable)
            ..where((t) => t.cashierId.equals(cashierId) & t.closedAt.isNull())
            ..orderBy([(t) => OrderingTerm.desc(t.openedAt)])
            ..limit(1))
          .getSingleOrNull();

  /// Opens a cash fund. Throws [StateError] if the cashier already has one open.
  Future<int> openCashFund({
    required int cashierId,
    required double amount,
    DateTime? openedAt,
  }) {
    return transaction(() async {
      if (await getOpenCashFund(cashierId) != null) {
        throw StateError('A cash fund is already open for this cashier.');
      }
      return into(cashierCashFundsTable).insert(CashierCashFundsTableCompanion.insert(
        cashierId: cashierId,
        amount: amount,
        openedAt: openedAt ?? DateTime.now(),
      ));
    });
  }

  Future<void> _closeOpenCashFund(int cashierId, DateTime closedAt) =>
      (update(cashierCashFundsTable)
            ..where((t) => t.cashierId.equals(cashierId) & t.closedAt.isNull()))
          .write(CashierCashFundsTableCompanion(closedAt: Value(closedAt)));

  Future<DateTime> getXReadingPeriodStart(int cashierId) async {
    final last = await (select(xReadingsTable)
          ..where((t) => t.cashierId.equals(cashierId))
          ..orderBy([(t) => OrderingTerm.desc(t.periodEnd)])
          ..limit(1))
        .getSingleOrNull();
    return last?.periodEnd ?? _epoch;
  }

  Future<int> closeXReading({
    required int cashierId,
    required String cashierName,
    required DateTime periodStart,
    required DateTime periodEnd,
    required double totalSales,
    required int transactionCount,
    required int voidedCount,
    required int refundedCount,
    required String paymentBreakdownJson,
    required String topProductsJson,
    required String discountsJson,
    required double totalDiscounts,
    required double vatableSales,
    required double vatAmount,
    required double vatExemptSales,
    required double averageSale,
    required double highestSale,
    required double lowestSale,
    required double cashCollected,
    required String paymentLedgersJson,
    required DateTime generatedAt,
    double startingCash = 0,
    double shiftCashSales = 0,
    double cashRefunds = 0,
    String onlineOrdersJson = '[]',
  }) =>
      into(xReadingsTable).insert(XReadingsTableCompanion.insert(
        cashierId: cashierId,
        cashierName: cashierName,
        periodStart: periodStart,
        periodEnd: periodEnd,
        generatedAt: generatedAt,
        totalSales: totalSales,
        transactionCount: transactionCount,
        voidedCount: voidedCount,
        refundedCount: refundedCount,
        paymentBreakdownJson: paymentBreakdownJson,
        topProductsJson: topProductsJson,
        discountsJson: Value(discountsJson),
        totalDiscounts: Value(totalDiscounts),
        vatableSales: Value(vatableSales),
        vatAmount: Value(vatAmount),
        vatExemptSales: Value(vatExemptSales),
        averageSale: Value(averageSale),
        highestSale: Value(highestSale),
        lowestSale: Value(lowestSale),
        cashCollected: Value(cashCollected),
        paymentLedgersJson: Value(paymentLedgersJson),
        startingCash: Value(startingCash),
        shiftCashSales: Value(shiftCashSales),
        cashRefunds: Value(cashRefunds),
        onlineOrdersJson: Value(onlineOrdersJson),
      ));

  Future<List<XReadingsTableData>> getXReadingHistory({
    required int limit,
    required int offset,
    int? cashierId,
  }) =>
      (select(xReadingsTable)
            ..where((t) => cashierId == null ? const Constant(true) : t.cashierId.equals(cashierId))
            ..orderBy([(t) => OrderingTerm.desc(t.generatedAt)])
            ..limit(limit, offset: offset))
          .get();

  Future<XReadingsTableData?> getXReadingById(int id) =>
      (select(xReadingsTable)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<DateTime> getDailyReportPeriodStart(int cashierId) async {
    final last = await (select(dailyReportsTable)
          ..where((t) => t.cashierId.equals(cashierId))
          ..orderBy([(t) => OrderingTerm.desc(t.periodEnd)])
          ..limit(1))
        .getSingleOrNull();
    return last?.periodEnd ?? _epoch;
  }

  Future<int> closeDailyReport({
    required int cashierId,
    required String cashierName,
    required DateTime periodStart,
    required DateTime periodEnd,
    required double grossSales,
    required double vatableSales,
    required double vatAmount,
    required double vatExemptSales,
    required double netOfTax,
    required int transactionCount,
    required int totalQtySold,
    required double cashSalesTotal,
    required int cashSalesCount,
    required String salesByProductJson,
    required String cashLedgerJson,
    required DateTime generatedAt,
    double startingCash = 0,
    double shiftCashSales = 0,
    double cashRefunds = 0,
  }) {
    // Closing the Daily Report ends the cashier's shift fund, so the next
    // shift starts with a fresh cash fund prompt.
    return transaction(() async {
      final id = await into(dailyReportsTable).insert(DailyReportsTableCompanion.insert(
        cashierId: cashierId,
        cashierName: cashierName,
        periodStart: periodStart,
        periodEnd: periodEnd,
        generatedAt: generatedAt,
        grossSales: grossSales,
        vatableSales: vatableSales,
        vatAmount: vatAmount,
        vatExemptSales: vatExemptSales,
        netOfTax: netOfTax,
        transactionCount: transactionCount,
        totalQtySold: totalQtySold,
        cashSalesTotal: cashSalesTotal,
        cashSalesCount: cashSalesCount,
        salesByProductJson: salesByProductJson,
        cashLedgerJson: cashLedgerJson,
        startingCash: Value(startingCash),
        shiftCashSales: Value(shiftCashSales),
        cashRefunds: Value(cashRefunds),
      ));
      await _closeOpenCashFund(cashierId, generatedAt);
      return id;
    });
  }

  Future<List<DailyReportsTableData>> getDailyReportHistory({
    required int limit,
    required int offset,
    int? cashierId,
  }) =>
      (select(dailyReportsTable)
            ..where((t) => cashierId == null ? const Constant(true) : t.cashierId.equals(cashierId))
            ..orderBy([(t) => OrderingTerm.desc(t.generatedAt)])
            ..limit(limit, offset: offset))
          .get();

  Future<DailyReportsTableData?> getDailyReportById(int id) =>
      (select(dailyReportsTable)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<DateTime> getZReadingPeriodStart() async {
    final last = await (select(zReadingsTable)
          ..orderBy([(t) => OrderingTerm.desc(t.periodEnd)])
          ..limit(1))
        .getSingleOrNull();
    return last?.periodEnd ?? _epoch;
  }

  /// The running cumulative balance carried forward from the last closed
  /// Z-Reading (its endingBalance), or 0 if none has been closed yet. Mirrors
  /// kiosk's backend, where beginningBalance is always the prior Z-Reading's
  /// endingBalance rather than a manually-counted cash drawer amount.
  Future<double> getLastZReadingEndingBalance() async {
    final last = await (select(zReadingsTable)
          ..orderBy([(t) => OrderingTerm.desc(t.zCounter)])
          ..limit(1))
        .getSingleOrNull();
    return last?.endingBalance ?? 0;
  }

  Future<int> getNextZCounter() async {
    final last = await (select(zReadingsTable)
          ..orderBy([(t) => OrderingTerm.desc(t.zCounter)])
          ..limit(1))
        .getSingleOrNull();
    return (last?.zCounter ?? 0) + 1;
  }

  Future<int> closeZReading({
    required int zCounter,
    required DateTime periodStart,
    required DateTime periodEnd,
    required int closedByUserId,
    required String closedByName,
    required int authorizedByUserId,
    required String authorizedByName,
    required double beginningBalance,
    required double endingBalance,
    required double totalSales,
    required double vatableSales,
    required double vatAmount,
    required double vatExemptSales,
    required int transactionCount,
    required int completedCount,
    required int voidedCount,
    required int refundedCount,
    required double discountTotal,
    required double cashCollected,
    required int totalQtySold,
    required String paymentBreakdownJson,
    required String salesByCashierJson,
    required String discountsJson,
    required String paymentLedgersJson,
    required DateTime generatedAt,
    String onlineOrdersJson = '[]',
  }) =>
      into(zReadingsTable).insert(ZReadingsTableCompanion.insert(
        zCounter: zCounter,
        periodStart: periodStart,
        periodEnd: periodEnd,
        generatedAt: generatedAt,
        closedByUserId: closedByUserId,
        closedByName: closedByName,
        authorizedByUserId: authorizedByUserId,
        authorizedByName: authorizedByName,
        beginningBalance: beginningBalance,
        endingBalance: endingBalance,
        totalSales: totalSales,
        vatableSales: vatableSales,
        vatAmount: vatAmount,
        vatExemptSales: vatExemptSales,
        transactionCount: transactionCount,
        completedCount: completedCount,
        voidedCount: voidedCount,
        refundedCount: refundedCount,
        discountTotal: discountTotal,
        cashCollected: cashCollected,
        totalQtySold: totalQtySold,
        paymentBreakdownJson: paymentBreakdownJson,
        salesByCashierJson: salesByCashierJson,
        discountsJson: Value(discountsJson),
        paymentLedgersJson: Value(paymentLedgersJson),
        onlineOrdersJson: Value(onlineOrdersJson),
      ));

  Future<List<ZReadingsTableData>> getZReadingHistory({required int limit, required int offset}) =>
      (select(zReadingsTable)
            ..orderBy([(t) => OrderingTerm.desc(t.generatedAt)])
            ..limit(limit, offset: offset))
          .get();

  Future<ZReadingsTableData?> getZReadingById(int id) =>
      (select(zReadingsTable)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// The cutoff before which [cashierId]'s sales are considered already
  /// reported and should no longer be voidable: the latest periodEnd among
  /// their last closed X-Reading, their last closed Daily Report, and the
  /// store-wide last closed Z-Reading.
  Future<DateTime> getVoidLockCutoff(int cashierId) async {
    final results = await Future.wait([
      getXReadingPeriodStart(cashierId),
      getDailyReportPeriodStart(cashierId),
      getZReadingPeriodStart(),
    ]);
    return results.reduce((a, b) => a.isAfter(b) ? a : b);
  }
}
