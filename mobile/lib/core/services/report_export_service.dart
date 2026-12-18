import 'dart:io';

import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../features/reports/entities/report_data.dart';
import '../csv/cash_fund_export_row.dart';

abstract final class ReportExportService {
  static Future<String> exportToCsv(
    ReportData report, {
    List<CashFundExportRow> cashFunds = const [],
  }) async {
    final rows = <List<Object?>>[
      ['Sales Report'],
      ['From', report.from.toIso8601String()],
      ['To', report.to.toIso8601String()],
      ['Total Sales', report.totalSales],
      ['Transaction Count', report.transactionCount],
      ['Average Order', report.averageOrder],
      [],
      ['Payment Breakdown'],
      ['Method', 'Total', 'Percentage'],
      for (final p in report.paymentBreakdown) [p.displayName, p.total, p.percentage],
      [],
      ['Top Products'],
      ['Name', 'Quantity', 'Total'],
      for (final p in report.topProducts) [p.name, p.quantity, p.total],
      [],
      ['Cash Funds'],
      ['Total Cash Funds', cashFunds.fold<double>(0, (s, f) => s + f.startingCash)],
      [
        'Cashier',
        'Opened At',
        'Closed At',
        'Starting Cash',
        'Cash Sales',
        'Cash Refunds',
        'Expected Cash in Drawer',
      ],
      for (final f in cashFunds)
        [
          f.cashierName,
          f.openedAt.toLocal().toIso8601String(),
          f.closedAt?.toLocal().toIso8601String() ?? 'Open',
          f.startingCash,
          f.cashSales,
          f.cashRefunds,
          f.expectedCashInDrawer,
        ],
    ];

    final csv = const ListToCsvConverter().convert(rows);

    final dir = await getTemporaryDirectory();
    final dateLabel = report.from.toIso8601String().split('T').first;
    final path = '${dir.path}/sales_report_$dateLabel.csv';
    await File(path).writeAsString(csv);

    return path;
  }

  static Future<void> shareCsv(String path) async {
    await Share.shareXFiles([XFile(path)], text: 'Sales report');
  }
}
