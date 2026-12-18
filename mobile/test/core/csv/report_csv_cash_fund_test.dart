import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/csv/cash_fund_export_row.dart';
import 'package:mobile/core/csv/report_csv_builder.dart';
import 'package:mobile/core/csv/report_csv_exporter.dart';
import 'package:mobile/core/csv/sale_item_export_row.dart';
import 'package:mobile/core/csv/transaction_export_row.dart';
import 'package:mobile/core/database/app_database.dart';
import 'package:mobile/features/cashier_accounting/daily_report/entities/daily_report_data.dart';
import 'package:mobile/features/cashier_accounting/x_reading/entities/x_reading_data.dart';

void main() {
  final now = DateTime(2026, 12, 18, 10);

  test('X-Reading CSV includes starting cash and the drawer totals', () {
    final csv = ReportCsvBuilder.buildXReading(
      XReadingData(
        id: null,
        cashierName: 'Ana',
        periodStart: now,
        periodEnd: now,
        generatedAt: now,
        totalSales: 1200,
        transactionCount: 3,
        voidedCount: 0,
        refundedCount: 0,
        paymentBreakdown: const [],
        topProducts: const [],
        paymentLedgers: const [],
        discounts: const [],
        totalDiscounts: 0,
        vatableSales: 0,
        vatAmount: 0,
        vatExemptSales: 0,
        averageSale: 0,
        highestSale: 0,
        lowestSale: 0,
        cashCollected: 600,
        startingCash: 1000,
        shiftCashSales: 750,
        cashRefunds: 100,
      ),
      const [],
      const [],
      storeName: 'Uncle Brew',
    );
    expect(csv, contains('Store Name,Uncle Brew'));
    expect(csv, contains('Starting Cash (Cash Fund),1000.00'));
    expect(csv, contains('Shift Cash Sales,750.00'));
    expect(csv, contains('Cash Refunds,100.00'));
    expect(csv, contains('Expected Cash in Drawer,1650.00'));
  });

  test('Daily Report CSV includes starting cash and the drawer totals', () {
    final csv = ReportCsvBuilder.buildDailyReport(
      DailyReportData(
        id: null,
        cashierName: 'Ana',
        periodStart: now,
        periodEnd: now,
        generatedAt: now,
        grossSales: 1350,
        vatableSales: 0,
        vatAmount: 0,
        vatExemptSales: 0,
        netOfTax: 1350,
        transactionCount: 4,
        totalQtySold: 6,
        cashSalesTotal: 750,
        cashSalesCount: 3,
        salesByProduct: const [],
        cashLedger: const [],
        startingCash: 1000,
        shiftCashSales: 750,
        cashRefunds: 100,
      ),
      const [],
      const [],
      storeName: 'Uncle Brew',
    );
    expect(csv, contains('Store Name,Uncle Brew'));
    expect(csv, contains('Starting Cash (Cash Fund),1000.00'));
    expect(csv, contains('Cash Sales Count,3'));
    expect(csv, contains('Expected Cash in Drawer,1650.00'));
    expect(csv, isNot(contains('Voided,0')), reason: 'no placeholder rows');
  });

  test('transactions CSV lists cash funds and split payment amounts', () {
    final csv = ReportCsvBuilder.buildTransactions(
      from: now,
      to: now,
      generatedAt: now,
      txns: [
        TransactionExportRow(
          id: 1,
          cashierName: 'Ana',
          createdAt: now,
          total: 300,
          discount: 0,
          status: 'completed',
          type: 'dine_in',
          refundedAmount: 0,
          paymentMethods: const ['cash', 'GCash'],
          paymentAmounts: const [100, 200],
        ),
      ],
      items: const [],
      cashFunds: [
        CashFundExportRow(
          cashierName: 'Ana',
          openedAt: now,
          closedAt: null,
          startingCash: 1000,
          cashSales: 100,
          cashRefunds: 0,
        ),
      ],
    );
    expect(csv, contains('Total Cash Funds,1000.00'));
    expect(csv, contains('Cashier,Opened At,Closed At,Starting Cash'));
    expect(csv, contains('Ana,2026-12-18 10:00,Open,1000.00,100.00,0.00,1100.00'));
    expect(csv, contains('Cash 100.00 + GCash 200.00'));
  });

  test('voided sales are listed but excluded from totals and item rows', () {
    TransactionExportRow row(int id, double total, String status) => TransactionExportRow(
          id: id,
          cashierName: 'Ana',
          createdAt: now,
          total: total,
          discount: 0,
          status: status,
          type: 'dine_in',
          refundedAmount: 0,
          paymentMethods: const ['cash'],
          paymentAmounts: [total],
        );
    final csv = ReportCsvBuilder.buildTransactions(
      from: now,
      to: now,
      generatedAt: now,
      txns: [row(1, 350, 'completed'), row(2, 80, 'voided')],
      items: [
        SaleItemExportRow(
          saleId: 1,
          productName: 'Burger',
          variantName: 'Regular',
          qty: 1,
          unitPrice: 350,
          discountAmount: 0,
        ),
        SaleItemExportRow(
          saleId: 2,
          productName: 'Fries',
          variantName: 'Regular',
          qty: 1,
          unitPrice: 80,
          discountAmount: 0,
        ),
      ],
    );
    expect(csv, contains('Total Transactions,2'));
    expect(csv, contains('Gross Total,350.00'));
    expect(csv, contains('Net Total,350.00'));
    expect(csv, contains('Burger'));
    expect(csv, isNot(contains('Fries')));
  });

  test('cashFunds reports each shift drawer that overlaps the range', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final ana = await db.into(db.usersTable).insert(
          UsersTableCompanion.insert(name: 'Ana', role: 'cashier', pinHash: 'x'),
        );
    final start = DateTime.now().subtract(const Duration(hours: 1));
    await db.cashierAccountingDao.openCashFund(cashierId: ana, amount: 500, openedAt: start);

    final saleId = await db.salesDao.insertSale(SalesTableCompanion.insert(
      total: 300,
      type: 'dine_in',
      cashierId: ana,
      status: 'completed',
      createdAt: start.add(const Duration(minutes: 5)),
    ));
    await db.salesDao.insertPayment(PaymentsTableCompanion.insert(
      saleId: saleId,
      method: 'cash',
      amount: 100,
      cashReceived: const Value(100),
      createdAt: start.add(const Duration(minutes: 5)),
    ));
    await db.salesDao.insertPayment(PaymentsTableCompanion.insert(
      saleId: saleId,
      method: 'GCash',
      amount: 200,
      createdAt: start.add(const Duration(minutes: 5)),
    ));

    final exporter = ReportCsvExporter(db.salesDao, db.cashierAccountingDao, db.storeInfoDao);
    final funds = await exporter.cashFunds(
      start.subtract(const Duration(days: 1)),
      DateTime.now(),
    );
    expect(funds, hasLength(1));
    expect(funds.single.cashierName, 'Ana');
    expect(funds.single.startingCash, 500);
    expect(funds.single.cashSales, 100);
    expect(funds.single.expectedCashInDrawer, 600);

    // A range entirely before the shift has no funds.
    expect(
      await exporter.cashFunds(
        start.subtract(const Duration(days: 3)),
        start.subtract(const Duration(days: 2)),
      ),
      isEmpty,
    );
  });
}
