import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/csv/report_csv_exporter.dart';
import '../../../../core/services/print_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../reports/entities/report_data.dart';
import '../entities/daily_report_data.dart';
import '../state/daily_report_notifier.dart';
import 'daily_report_screen.dart';
import '../../shared/export_csv_button.dart';

class DailyReportHistoryScreen extends ConsumerWidget {
  const DailyReportHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(dailyReportHistoryProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Daily Report History'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      body: historyAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load history: $e')),
        data: (rows) {
          if (rows.isEmpty) {
            return const Center(child: Text('No closed Daily Reports yet'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder:
                (context, i) => _HistoryTile(
                  row: rows[i],
                  onTap:
                      () => context.push(
                        '/cashier-accounting/daily-report/history/${rows[i].id}',
                      ),
                ),
          );
        },
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final DailyReportsTableData row;
  final VoidCallback onTap;
  const _HistoryTile({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          onTap: onTap,
          title: Text(
            'Daily Report #${row.id}',
            style: AppTextStyles.headingSm,
          ),
          subtitle: Text(
            '${row.cashierName} • ${DateFormat('MMM d, y h:mm a').format(row.generatedAt.toLocal())}',
            style: AppTextStyles.bodySm.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          trailing: Text(
            'PHP ${row.grossSales.toStringAsFixed(2)}',
            style: AppTextStyles.headingSm,
          ),
        ),
      ),
    );
  }
}

/// Read-only reprint view for a single closed Daily Report history row.
class DailyReportReprintScreen extends HookConsumerWidget {
  final int historyId;
  const DailyReportReprintScreen({super.key, required this.historyId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rowAsync = ref.watch(dailyReportHistoryRowProvider(historyId));
    final isPrinting = useState(false);

    Future<void> handlePrint(DailyReportData data) async {
      if (isPrinting.value) return;
      isPrinting.value = true;
      try {
        final printed = await PrintService.printDailyReport(data);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(printed ? 'Daily Report sent to printer' : 'Printing failed (check printer connection).'),
          ),
        );
      } finally {
        isPrinting.value = false;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('Daily Report #$historyId'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        actions: [
          ExportCsvButton(
            onExport: switch (rowAsync.value) {
              final row? => () => ref.read(reportCsvExporterProvider).
                  exportDailyReport(_toDailyReportData(row), cashierId: row.cashierId),
              null => null,
            },
          ),
          IconButton(
            icon: isPrinting.value
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.print_rounded),
            tooltip: 'Reprint',
            onPressed: rowAsync.value == null || isPrinting.value
                ? null
                : () => handlePrint(_toDailyReportData(rowAsync.value!)),
          ),
        ],
      ),
      body: rowAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load Daily Report: $e')),
        data: (row) {
          if (row == null) {
            return const Center(child: Text('Daily Report not found'));
          }
          return DailyReportBody(data: _toDailyReportData(row));
        },
      ),
    );
  }

  DailyReportData _toDailyReportData(DailyReportsTableData row) {
    final salesByProduct =
        (jsonDecode(row.salesByProductJson) as List)
            .map(
              (e) => TopProductData(
                name: e['name'] as String,
                quantity: e['quantity'] as int,
                total: (e['total'] as num).toDouble(),
              ),
            )
            .toList();
    // Rows closed before the per-entry ledger upgrade store {date, total}
    // instead of {time, reference, amount}; fall back gracefully so old
    // history entries still render (as a single entry for that date).
    final cashLedger =
        (jsonDecode(row.cashLedgerJson) as List)
            .map((e) => e as Map<String, dynamic>)
            .map(
              (e) => e.containsKey('time')
                  ? CashLedgerEntry(
                      time: DateTime.parse(e['time'] as String),
                      reference: e['reference'] as String?,
                      amount: (e['amount'] as num).toDouble(),
                    )
                  : CashLedgerEntry(
                      time: DateTime.parse(e['date'] as String),
                      reference: null,
                      amount: (e['total'] as num).toDouble(),
                    ),
            )
            .toList();

    return DailyReportData(
      id: row.id,
      cashierName: row.cashierName,
      periodStart: row.periodStart,
      periodEnd: row.periodEnd,
      generatedAt: row.generatedAt,
      grossSales: row.grossSales,
      vatableSales: row.vatableSales,
      vatAmount: row.vatAmount,
      vatExemptSales: row.vatExemptSales,
      netOfTax: row.netOfTax,
      transactionCount: row.transactionCount,
      totalQtySold: row.totalQtySold,
      cashSalesTotal: row.cashSalesTotal,
      cashSalesCount: row.cashSalesCount,
      salesByProduct: salesByProduct,
      cashLedger: cashLedger,
      startingCash: row.startingCash,
      // Rows closed before shift drawer totals existed only had this period's cash.
      shiftCashSales: row.shiftCashSales == 0 && row.cashRefunds == 0
          ? row.cashSalesTotal
          : row.shiftCashSales,
      cashRefunds: row.cashRefunds,
    );
  }
}
