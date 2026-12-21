import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/csv/report_csv_exporter.dart';
import '../../../../core/services/print_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../reports/view/report_preview_widgets.dart';
import '../../../auth/state/auth_providers.dart';
import '../../../auth/state/auth_state.dart';
import '../../shared/confirm_close_reading.dart';
import '../../shared/export_csv_button.dart';
import '../entities/x_reading_data.dart';
import '../state/x_reading_notifier.dart';

class XReadingScreen extends HookConsumerWidget {
  const XReadingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dataAsync = ref.watch(xReadingProvider);
    final isClosing = useState(false);
    final canClose = (dataAsync.value?.transactionCount ?? 0) > 0;

    Future<void> handleClose() async {
      final data = dataAsync.value;
      if (data == null || isClosing.value) return;

      final confirmed = await confirmCloseReading(
        context,
        reading: 'X-Reading',
        transactionCount: data.transactionCount,
        total: data.totalSales,
        storeWide: false,
        confirmLabel: 'Close & Print',
      );
      if (!confirmed) return;

      isClosing.value = true;
      try {
        await ref.read(xReadingProvider.notifier).close();
        final printed = await PrintService.printXReading(data);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(printed
                ? 'X-Reading closed and printed'
                : 'X-Reading closed. Printing failed (check printer connection).'),
          ),
        );
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to close X-Reading: $e')),
        );
      } finally {
        isClosing.value = false;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('X-Reading'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            icon: const Icon(Icons.history_rounded),
            tooltip: 'History',
            onPressed: () => context.push('/cashier-accounting/x-reading/history'),
          ),
          ExportCsvButton(
            onExport: dataAsync.value == null
                ? null
                : () {
                    final auth = ref.read(authNotifierProvider);
                    return ref.read(reportCsvExporterProvider).exportXReading(
                          dataAsync.value!,
                          cashierId: auth is AuthAuthenticated ? auth.user.id : null,
                        );
                  },
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.read(xReadingProvider.notifier).refresh(),
          ),
        ],
      ),
      body: dataAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ReportErrorView(message: 'Failed to load X-Reading: $e'),
        data: (data) => Column(
          children: [
            Expanded(child: XReadingReportBody(data: data)),
            if (!canClose)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Text(
                  'Nothing to close yet. Make a sale first.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySm.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            if (canClose)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: AppSpacing.touchMin,
                  child: OutlinedButton.icon(
                    onPressed: isClosing.value
                        ? null
                        : () async {
                            final printed = await PrintService.printXReading(data);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  printed
                                      ? 'Printed. The reading is still open.'
                                      : 'Printing failed. Check the printer connection.',
                                ),
                              ),
                            );
                          },
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('Print without closing'),
                  ),
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: isClosing.value || !canClose ? null : handleClose,
                    icon: isClosing.value
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.print_rounded),
                    label: Text(isClosing.value ? 'Closing…' : 'Close & Print X-Reading'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared receipt-style rendering of an [XReadingData] snapshot, used by both
/// the live [XReadingScreen] and the read-only history reprint view.
class XReadingReportBody extends StatelessWidget {
  final XReadingData data;
  const XReadingReportBody({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    return ReportReceiptCard(
      children: [
        const ReportStoreHeader(),
        const Gap(12),
        Text(
          'X-READING',
          textAlign: TextAlign.center,
          style: AppTextStyles.headingSm.copyWith(color: AppColors.primary, fontWeight: FontWeight.w800),
        ),
        const Gap(4),
        ReportStatusBadge(isClosed: data.id != null, closedLabel: 'CLOSED #${data.id}'),
        const Gap(8),
        const ReportDivider(),
        const Gap(6),
        ReportKeyValueRow('Cashier', data.cashierName),
        ReportPeriodRow(formatReportPeriod(data.periodStart, data.periodEnd)),
        ReportKeyValueRow('Generated', DateFormat.yMd().add_jm().format(data.generatedAt.toLocal())),
        const Gap(6),
        const ReportDivider(),
        const Gap(6),
        ReportSection(
          title: 'SALES SUMMARY',
          rows: [
            for (final p in data.paymentBreakdown) ReportAmountRow(p.displayName, p.total),
            ReportAmountRow('Total Sales', data.totalSales, bold: true),
          ],
        ),
        for (final ledger in data.paymentLedgers) PaymentLedgerSection(ledger: ledger),
        OnlineOrdersSection(ledger: data.onlineOrders),
        ReportSection(
          title: 'TRANSACTION SUMMARY',
          rows: [
            ReportCountRow('Completed', data.transactionCount),
            ReportCountRow('Voided', data.voidedCount),
            ReportCountRow('Refunded', data.refundedCount),
          ],
        ),
        ReportSection(
          title: 'DISCOUNT SUMMARY',
          rows: [
            for (final d in data.discounts) ReportAmountRow(d.name, d.amount),
            ReportAmountRow('Total Discounts', data.totalDiscounts, bold: true),
          ],
        ),
        ReportSection(
          title: 'TAX SUMMARY',
          rows: [
            ReportAmountRow('VAT Sales', data.vatableSales),
            ReportAmountRow('VAT Amount', data.vatAmount),
            ReportAmountRow('VAT-Exempt Sales', data.vatExemptSales),
          ],
        ),
        ReportSection(
          title: 'CASH COLLECTED',
          rows: [
            ReportAmountRow('Cash Collected (this reading)', data.cashCollected, bold: true),
          ],
        ),
        ReportSection(
          title: 'CASH IN DRAWER (THIS SHIFT)',
          rows: [
            ReportAmountRow('Starting Cash (Cash Fund)', data.startingCash),
            ReportAmountRow('Cash Sales', data.shiftCashSales),
            ReportAmountRow('Less: Cash Refunds', data.cashRefunds),
            ReportAmountRow('Expected Cash in Drawer', data.expectedCashInDrawer, bold: true),
          ],
        ),
        ReportSection(
          title: 'OTHER SUMMARY',
          rows: [
            ReportAmountRow('Average Sale', data.averageSale),
            ReportAmountRow('Highest Sale', data.highestSale),
            ReportAmountRow('Lowest Sale', data.lowestSale),
          ],
          showDividerAfter: false,
        ),
      ],
    );
  }
}
