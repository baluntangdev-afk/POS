import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/experimental/mutation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../styles/color_set.dart';
import '../../../styles/responsive/responsive_value.dart';
import '../../../theme/pos_design.dart';
import '../../../widgets/message_dialog.dart';
import '../../../widgets/network_error_dialog.dart';
import '../../../widgets/supervisor_authorization_dialog.dart';
import '../../../widgets/top_app_bar.dart';
import '../../../widgets/windows_scaffold.dart';
import '../entities/z_reading.dart';
import '../state/cashier_report_history_notifier.dart';
import '../state/cashier_x_reading_notifier.dart' show cashierReportPosTerminalProvider;
import '../state/z_reading_notifier.dart';
import 'report_preview_widgets.dart';

class CashierZReadingScreen extends ConsumerStatefulWidget {
  const CashierZReadingScreen({super.key, this.historyId});

  /// When set, shows a previously closed Z-Reading from history (read-only, Reprint only)
  /// instead of the live in-progress preview.
  final String? historyId;

  @override
  ConsumerState<CashierZReadingScreen> createState() => _CashierZReadingScreenState();
}

class _CashierZReadingScreenState extends ConsumerState<CashierZReadingScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.historyId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(zReadingNotifierProvider.notifier).load();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final historyId = widget.historyId;
    final state =
        historyId != null
            ? ref.watch(zReadingHistoryDetailProvider(historyId))
            : ref.watch(zReadingNotifierProvider);

    final body = Column(
      children: [
        const TopAppBar(title: 'Z-Reading'),
        Expanded(
          child: state.when(
            loading: () => const Center(child: CircularProgressIndicator(color: ColorSet.primary)),
            error:
                (error, _) => ReportErrorView(
                  message: 'Failed to load Z-Reading',
                  onRetry:
                      historyId != null
                          ? () => ref.invalidate(zReadingHistoryDetailProvider(historyId))
                          : () => ref.read(zReadingNotifierProvider.notifier).load(),
                ),
            data: (report) {
              if (report == null) {
                return const Center(child: CircularProgressIndicator(color: ColorSet.primary));
              }
              return _ReportPreview(report: report, isHistory: historyId != null);
            },
          ),
        ),
      ],
    );

    return WindowsScaffold(backgroundColor: ColorSet.background, body: body);
  }
}

class _ReportPreview extends ConsumerWidget {
  const _ReportPreview({required this.report, required this.isHistory});

  final ZReading report;
  final bool isHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = context.responsive;
    final terminalAsync = ref.watch(cashierReportPosTerminalProvider);

    return Column(
      children: [
        Expanded(
          child: ReportReceiptCard(
            children: [
              if (terminalAsync case AsyncData(:final value)) ...[
                ReportStoreHeader(terminal: value),
                const Gap(12),
              ],
              Text(
                'Z-READING',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: r.value<double>(kiosk: 16, tablet: 15, phone: 14),
                  fontWeight: FontWeight.w800,
                  color: ColorSet.primary,
                ),
              ),
              if (report.zCounter != null)
                Text(
                  'Z-Counter: ${report.zCounter}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: r.value<double>(kiosk: 13, tablet: 13, phone: 12)),
                ),
              const Gap(8),
              const ReportDashedDivider(),
              const Gap(6),
              ReportPeriodRow(formatReportPeriod(report.periodStart, report.periodEnd)),
              ReportKeyValueRow(
                'Generated',
                DateFormat.yMd().add_jm().format(report.reportGeneratedAt.toLocal()),
              ),
              if (report.closedByName != null) ReportKeyValueRow('Closed by', report.closedByName!),
              if (report.authorizedByName != null)
                ReportKeyValueRow('Authorized by', report.authorizedByName!),
              const Gap(6),
              const ReportDashedDivider(),
              const Gap(6),
              ReportSection(
                title: 'GRAND TOTAL',
                rows: [
                  ReportAmountRow('Beginning Balance', report.beginningBalance),
                  ReportAmountRow('Ending Balance', report.endingBalance, bold: true),
                ],
              ),
              ReportSection(
                title: 'SALES SUMMARY',
                rows: [
                  for (final entry in report.salesByPaymentMethod)
                    ReportAmountRow(entry.name, entry.amount),
                  ReportAmountRow('Total Sales', report.totalSales, bold: true),
                ],
              ),
              ReportSection(
                title: 'SALES BY CATEGORY',
                rows: [
                  for (final entry in report.salesByCategory)
                    ReportAmountRow('${entry.name} [${entry.quantity}]', entry.amount),
                ],
              ),
              ReportSection(
                title: 'TRANSACTION SUMMARY',
                rows: [
                  ReportCountRow('Total', report.totalTransactions),
                  ReportCountRow('Completed', report.completedTransactions),
                  ReportCountRow('Voided', report.voidedTransactions),
                  ReportCountRow('Refunded', report.refundedTransactions),
                ],
              ),
              ReportSection(
                title: 'DISCOUNT SUMMARY',
                rows: [
                  for (final entry in report.discounts) ReportAmountRow(entry.name, entry.amount),
                  ReportAmountRow('Total Discounts', report.totalDiscounts, bold: true),
                ],
              ),
              ReportSection(
                title: 'TAX SUMMARY',
                rows: [
                  ReportAmountRow('VAT Sales', report.vatSales),
                  ReportAmountRow('VAT Amount', report.vatAmount),
                  ReportAmountRow('VAT-Exempt Sales', report.vatExemptSales),
                ],
              ),
              ReportSection(
                title: 'CASH COLLECTED',
                rows: [ReportAmountRow('Cash Collected', report.cashCollected, bold: true)],
              ),
              ReportSection(
                title: 'SALES BY CASHIER',
                rows: [
                  for (final entry in report.salesByCashier)
                    ReportAmountRow(
                      '${entry.cashierName} [${entry.transactionCount}]',
                      entry.salesTotal,
                    ),
                ],
                showDividerAfter: false,
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            r.value<double>(kiosk: 48, tablet: 32, phone: 20),
            0,
            r.value<double>(kiosk: 48, tablet: 32, phone: 20),
            r.value<double>(kiosk: 24, tablet: 20, phone: 16),
          ),
          child: isHistory ? _ReprintButton(report: report) : const _ReportActions(),
        ),
      ],
    );
  }
}

class _ReportActions extends ConsumerWidget {
  const _ReportActions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTransactions = ref.watch(
      zReadingNotifierProvider.select((it) => it.value?.periodStart != null),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!hasTransactions) ...[
          const Text(
            'No unreported transactions yet. Ring up sales first to enable these actions.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: POSColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Gap(POSSpacing.sm),
        ],
        const _MenuSamplePreviewButton(),
        const Gap(POSSpacing.sm),
        const _PrintButton(),
      ],
    );
  }
}

class _MenuSamplePreviewButton extends ConsumerWidget {
  const _MenuSamplePreviewButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = context.responsive;
    final action = ZReadingNotifier.samplePreviewAction;
    final status = ref.watch(action);
    final isPending = status is MutationPending;
    final hasTransactions = ref.watch(
      zReadingNotifierProvider.select((it) => it.value?.periodStart != null),
    );

    ref.listen(action, (previous, next) {
      if (next case MutationError(:final error)) {
        showNetworkErrorDialog(context, error: error);
      }
      if (next case MutationSuccess(:final value) when context.mounted) {
        showDialog<void>(
          context: context,
          builder: (_) => _MenuSamplePreviewDialog(preview: value),
        );
      }
    });

    return SizedBox(
      width: double.infinity,
      height: r.value<double>(kiosk: 56, tablet: 50, phone: 48),
      child: OutlinedButton.icon(
        onPressed:
            isPending || !hasTransactions
                ? null
                : () {
                  action
                      .run(
                        ref,
                        (txn) =>
                            txn.get(zReadingNotifierProvider.notifier).generateMenuSamplePreview(),
                      )
                      .ignore();
                },
        icon:
            isPending
                ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                : const Icon(Icons.shuffle_rounded),
        label: Text(isPending ? 'Generating Sample...' : 'Generate 40% Menu Orders Sample'),
        style: OutlinedButton.styleFrom(
          foregroundColor: ColorSet.primary,
          side: const BorderSide(color: ColorSet.primary),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.full)),
        ),
      ),
    );
  }
}

class _MenuSamplePreviewDialog extends ConsumerWidget {
  const _MenuSamplePreviewDialog({required this.preview});

  final ZReadingMenuSamplePreview preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = context.responsive;
    final printAction = ZReadingNotifier.printSampleAction;
    final printStatus = ref.watch(printAction);
    final isPrinting = printStatus is MutationPending;
    final buttonHeight = r.value<double>(kiosk: 56, tablet: 50, phone: 48);
    final terminalAsync = ref.watch(cashierReportPosTerminalProvider);

    ref.listen(printAction, (previous, next) {
      if (next case MutationError(:final error)) {
        showNetworkErrorDialog(context, error: error);
      }
      if (next is MutationSuccess && context.mounted) {
        showMessageDialog(
          context,
          type: DialogType.success,
          title: 'Sample Printed',
          message: 'The non-official 40% menu sample has been sent to the printer.',
        );
      }
    });

    return Dialog.fullscreen(
      backgroundColor: ColorSet.background,
      child: SafeArea(
        child: Column(
          children: [
            const TopAppBar(title: '40% Menu Sample Receipt'),
            Expanded(
              child: ReportReceiptCard(
                children: [
                  if (terminalAsync case AsyncData(:final value)) ...[
                    ReportStoreHeader(terminal: value),
                    const Gap(12),
                  ],
                  Text(
                    'MENU SAMPLE PREVIEW',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: r.value<double>(kiosk: 16, tablet: 15, phone: 14),
                      fontWeight: FontWeight.w800,
                      color: ColorSet.primary,
                    ),
                  ),
                  Text(
                    'NON-OFFICIAL - NOT FOR CLOSING',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: r.value<double>(kiosk: 12, tablet: 12, phone: 11),
                      fontWeight: FontWeight.w700,
                      color: POSColors.textSecondary,
                    ),
                  ),
                  Text(
                    '${preview.includedPercentage}% RANDOM MENU ORDERS',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: r.value<double>(kiosk: 13, tablet: 13, phone: 12)),
                  ),
                  Text(
                    '${preview.includedOrderCount} of ${preview.sourceOrderCount} orders',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: r.value<double>(kiosk: 12, tablet: 12, phone: 11)),
                  ),
                  const Gap(8),
                  const ReportDashedDivider(),
                  const Gap(6),
                  ReportPeriodRow(formatReportPeriod(preview.periodStart, preview.periodEnd)),
                  ReportKeyValueRow(
                    'Generated',
                    DateFormat.yMd().add_jm().format(preview.reportGeneratedAt.toLocal()),
                  ),
                  const Gap(6),
                  const ReportDashedDivider(),
                  const Gap(6),
                  ReportSection(
                    title: 'GRAND TOTAL',
                    rows: [
                      ReportAmountRow('Beginning Balance', preview.beginningBalance),
                      ReportAmountRow('Ending Balance', preview.endingBalance, bold: true),
                    ],
                  ),
                  ReportSection(
                    title: 'SALES SUMMARY',
                    rows: [
                      for (final entry in preview.salesByPaymentMethod)
                        ReportAmountRow(entry.name, entry.amount),
                      ReportAmountRow('Total Sales', preview.totalSales, bold: true),
                    ],
                  ),
                  ReportSection(
                    title: 'SALES BY CATEGORY',
                    rows: [
                      for (final entry in preview.salesByCategory)
                        ReportAmountRow('${entry.name} [${entry.quantity}]', entry.amount),
                    ],
                  ),
                  ReportSection(
                    title: 'TRANSACTION SUMMARY',
                    rows: [
                      ReportCountRow('Total', preview.totalTransactions),
                      ReportCountRow('Completed', preview.completedTransactions),
                      ReportCountRow('Voided', preview.voidedTransactions),
                      ReportCountRow('Refunded', preview.refundedTransactions),
                    ],
                  ),
                  ReportSection(
                    title: 'DISCOUNT SUMMARY',
                    rows: [
                      for (final entry in preview.discounts)
                        ReportAmountRow(entry.name, entry.amount),
                      ReportAmountRow('Total Discounts', preview.totalDiscounts, bold: true),
                    ],
                  ),
                  ReportSection(
                    title: 'TAX SUMMARY',
                    rows: [
                      ReportAmountRow('VAT Sales', preview.vatSales),
                      ReportAmountRow('VAT Amount', preview.vatAmount),
                      ReportAmountRow('VAT-Exempt Sales', preview.vatExemptSales),
                    ],
                  ),
                  ReportSection(
                    title: 'CASH COLLECTED',
                    rows: [ReportAmountRow('Cash Collected', preview.cashCollected, bold: true)],
                  ),
                  ReportSection(
                    title: 'OTHER SUMMARY',
                    rows: [ReportCountRow('Total Qty Sold', preview.totalQuantitySold)],
                  ),
                  ReportSection(
                    title: 'SALES BY CASHIER',
                    rows: [
                      for (final entry in preview.salesByCashier)
                        ReportAmountRow(
                          '${entry.cashierName} [${entry.transactionCount}]',
                          entry.salesTotal,
                        ),
                    ],
                    showDividerAfter: false,
                  ),
                  const Gap(8),
                  Text(
                    preview.note,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: r.value<double>(kiosk: 11, tablet: 11, phone: 10),
                      fontWeight: FontWeight.w600,
                      color: POSColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                r.value<double>(kiosk: 48, tablet: 32, phone: 20),
                0,
                r.value<double>(kiosk: 48, tablet: 32, phone: 20),
                r.value<double>(kiosk: 24, tablet: 20, phone: 16),
              ),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: buttonHeight,
                    child: FilledButton.icon(
                      onPressed:
                          isPrinting
                              ? null
                              : () {
                                printAction
                                    .run(
                                      ref,
                                      (txn) => txn
                                          .get(zReadingNotifierProvider.notifier)
                                          .printMenuSamplePreview(preview),
                                    )
                                    .ignore();
                              },
                      icon:
                          isPrinting
                              ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                              : const Icon(Icons.print_rounded),
                      label: Text(isPrinting ? 'Printing...' : 'Print Sample Receipt'),
                      style: FilledButton.styleFrom(
                        backgroundColor: ColorSet.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(POSRadius.full),
                        ),
                      ),
                    ),
                  ),
                  const Gap(POSSpacing.sm),
                  SizedBox(
                    width: double.infinity,
                    height: buttonHeight,
                    child: OutlinedButton(
                      onPressed: isPrinting ? null : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ColorSet.primary,
                        side: const BorderSide(color: ColorSet.primary),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(POSRadius.full),
                        ),
                      ),
                      child: const Text('Back to Z-Reading'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrintButton extends ConsumerWidget {
  const _PrintButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = context.responsive;
    final printAction = ZReadingNotifier.printAction;
    final printStatus = ref.watch(printAction);
    final isPending = printStatus is MutationPending;
    final hasTransactions = ref.watch(
      zReadingNotifierProvider.select((it) => it.value?.periodStart != null),
    );

    ref.listen(printAction, (prev, next) {
      if (next case MutationError(:final error)) {
        showNetworkErrorDialog(context, error: error);
      }
      if (next is MutationSuccess) {
        showMessageDialog(
          context,
          type: DialogType.success,
          title: 'Report Printed',
          message: 'The Z-Reading report has been sent to the printer.',
        );
      }
    });

    Future<void> onPressed() async {
      final result = await SupervisorAuthorizationDialog.show(
        context,
        title: 'Z-Reading Close Authorization',
        warningMessage:
            "Closing a Z-Reading permanently resets the day's totals. Admin or supervisor "
            'authorization is required to proceed.',
        ctaLabel: 'Authorize Close',
        ctaIcon: Icons.lock_open_rounded,
      );
      if (result == null || !context.mounted) return;

      printAction.run(ref, (txn) {
        return txn
            .get(zReadingNotifierProvider.notifier)
            .close(authorizerId: result.authorizerId, pin: result.pin);
      }).ignore();
    }

    return SizedBox(
      width: double.infinity,
      height: r.value<double>(kiosk: 56, tablet: 50, phone: 44),
      child: FilledButton.icon(
        onPressed: isPending || !hasTransactions ? null : onPressed,
        icon:
            isPending
                ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
                : const Icon(Icons.print_rounded),
        label: Text(isPending ? 'Printing...' : 'Print Z-Reading'),
        style: FilledButton.styleFrom(
          backgroundColor: ColorSet.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.full)),
        ),
      ),
    );
  }
}

class _ReprintButton extends ConsumerWidget {
  const _ReprintButton({required this.report});

  final ZReading report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = context.responsive;
    final printAction = ZReadingNotifier.printAction;
    final printStatus = ref.watch(printAction);
    final isPending = printStatus is MutationPending;

    ref.listen(printAction, (prev, next) {
      if (next case MutationError(:final error)) {
        showNetworkErrorDialog(context, error: error);
      }
      if (next is MutationSuccess) {
        showMessageDialog(
          context,
          type: DialogType.success,
          title: 'Report Reprinted',
          message: 'The Z-Reading report has been sent to the printer.',
        );
      }
    });

    return SizedBox(
      width: double.infinity,
      height: r.value<double>(kiosk: 56, tablet: 50, phone: 44),
      child: FilledButton.icon(
        onPressed:
            isPending
                ? null
                : () {
                  printAction.run(ref, (txn) {
                    return txn.get(zReadingNotifierProvider.notifier).reprint(report);
                  }).ignore();
                },
        icon:
            isPending
                ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
                : const Icon(Icons.print_rounded),
        label: Text(isPending ? 'Printing...' : 'Reprint Z-Reading'),
        style: FilledButton.styleFrom(
          backgroundColor: ColorSet.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.full)),
        ),
      ),
    );
  }
}
