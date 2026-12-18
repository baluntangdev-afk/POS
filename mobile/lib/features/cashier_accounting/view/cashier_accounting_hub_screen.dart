import 'package:calendar_date_picker2/calendar_date_picker2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/csv/report_csv_exporter.dart';
import '../../../core/services/report_email_recipients.dart';
import '../../../core/services/report_email_sender.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_shadows.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../auth/state/auth_providers.dart';
import '../../auth/state/auth_state.dart';
import '../../cash_fund/state/cash_fund_notifier.dart';
import '../../cash_fund/view/cash_fund_dialog.dart';
import '../../transactions/view/refund_auth_dialog.dart';
import '../shared/report_email_recipients_dialog.dart';
import '../state/end_of_day_provider.dart';

class _HubTile {
  final String label;
  final String description;
  final IconData icon;
  final Color accent;
  final String route;
  final String historyRoute;

  const _HubTile({
    required this.label,
    required this.description,
    required this.icon,
    required this.accent,
    required this.route,
    required this.historyRoute,
  });
}

const _kTiles = [
  _HubTile(
    label: 'X-Reading',
    description: 'Per-cashier running sales snapshot',
    icon: Icons.receipt_long_rounded,
    accent: AppColors.primary,
    route: '/cashier-accounting/x-reading',
    historyRoute: '/cashier-accounting/x-reading/history',
  ),
  _HubTile(
    label: 'Daily Report',
    description: 'Per-cashier VAT & cash summary',
    icon: Icons.summarize_rounded,
    accent: Color(0xFF27AE60),
    route: '/cashier-accounting/daily-report',
    historyRoute: '/cashier-accounting/daily-report/history',
  ),
  _HubTile(
    label: 'Z-Reading',
    description: 'Store-wide end-of-day closing',
    icon: Icons.point_of_sale_rounded,
    accent: Color(0xFF8E44AD),
    route: '/cashier-accounting/z-reading',
    historyRoute: '/cashier-accounting/z-reading/history',
  ),
];

class CashierAccountingHubScreen extends ConsumerWidget {
  const CashierAccountingHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Z-Reading is store-wide, so closing the day is for admins and
    // supervisors; cashiers keep their own X-Reading and Daily Report.
    final authState = ref.watch(authNotifierProvider);
    final canCloseDay =
        authState is AuthAuthenticated && authState.user.isAdminOrSupervisor;
    final tiles = [
      for (final tile in _kTiles)
        if (canCloseDay || tile.label != 'Z-Reading') tile,
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/dashboard');
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Cashier Accounting'),
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            onPressed: () {
              context.go('/dashboard');
            },
            icon: Icon(Icons.arrow_back),
          ),
          actions: const [_ExportPopupButton()],
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            const _EndOfDayCard(),
            const Gap(AppSpacing.md),
            const _CashFundCard(),
            for (final tile in tiles) ...[
              const Gap(AppSpacing.md),
              _HubCard(tile: tile),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExportPopupButton extends HookConsumerWidget {
  const _ExportPopupButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isExporting = useState(false);

    Future<DateTimeRange?> pickRange() async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final result = await showCalendarDatePicker2Dialog(
        context: context,
        dialogSize: const Size(325, 400),
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        dialogBackgroundColor: AppColors.surface,
        value: [DateTime(now.year, now.month, 1), today],
        config: CalendarDatePicker2WithActionButtonsConfig(
          calendarType: CalendarDatePicker2Type.range,
          firstDate: DateTime(2020),
          lastDate: today,
          currentDate: today,
          selectedDayHighlightColor: AppColors.primary,
          selectedRangeHighlightColor: AppColors.primary.withValues(
            alpha: 0.12,
          ),
          dayTextStyle: AppTextStyles.bodyMd.copyWith(
            color: AppColors.textPrimary,
          ),
          selectedDayTextStyle: AppTextStyles.bodyMd.copyWith(
            color: AppColors.textOnPrimary,
            fontWeight: FontWeight.w700,
          ),
          todayTextStyle: AppTextStyles.bodyMd.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w700,
          ),
          disabledDayTextStyle: AppTextStyles.bodyMd.copyWith(
            color: AppColors.textDisabled,
          ),
          weekdayLabelTextStyle: AppTextStyles.labelMd.copyWith(
            color: AppColors.textSecondary,
          ),
          controlsTextStyle: AppTextStyles.labelLg.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
          okButtonTextStyle: AppTextStyles.labelLg.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w700,
          ),
          cancelButtonTextStyle: AppTextStyles.labelLg.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      );

      if (result == null || result.isEmpty || result.first == null) return null;
      final start = result.first!;
      final end = result.length > 1 && result[1] != null ? result[1]! : start;
      return DateTimeRange(start: start, end: end);
    }

    Future<void> runDownload(DateTime from, DateTime to) async {
      isExporting.value = true;
      try {
        final exporter = ref.read(reportCsvExporterProvider);
        final filename = await exporter.exportTransactions(from: from, to: to);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Saved to Downloads/POS Backups/$filename')),
          );
        }
      } on Exception {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Export failed — check storage space'),
            ),
          );
        }
      } finally {
        if (context.mounted) isExporting.value = false;
      }
    }

    Future<void> runEmail(DateTime from, DateTime to) async {
      final recipients = await showReportEmailRecipientsDialog(context);
      if (recipients == null || recipients.isEmpty) return;

      try {
        await ReportEmailRecipients.save(recipients);
      } on Exception {
        // non-fatal: failing to remember recipients shouldn't block emailing
      }

      isExporting.value = true;
      try {
        final exporter = ref.read(reportCsvExporterProvider);
        final file = await exporter.writeTransactionsTempFile(
          from: from,
          to: to,
        );
        final dateFmt = DateFormat('yyyy-MM-dd');
        final label = '${dateFmt.format(from)} to ${dateFmt.format(to)}';
        await ref
            .read(reportEmailSenderProvider)
            .send(
              recipients: recipients,
              subject: 'Transactions $label',
              body: 'Attached: all transactions from $label.',
              attachment: file,
            );
        if (context.mounted) {
          final n = recipients.length;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Sent to $n recipient${n == 1 ? '' : 's'}')),
          );
        }
      } on ReportEmailException catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(e.message)));
        }
      } on Exception {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Export failed — check storage space'),
            ),
          );
        }
      } finally {
        if (context.mounted) isExporting.value = false;
      }
    }

    Future<void> onSelected(String value) async {
      final range = await pickRange();
      if (range == null) return;
      final from = DateTime(
        range.start.year,
        range.start.month,
        range.start.day,
      );
      final to = DateTime(
        range.end.year,
        range.end.month,
        range.end.day,
        23,
        59,
        59,
        999,
      );

      switch (value) {
        case 'download':
          await runDownload(from, to);
        case 'email':
          await runEmail(from, to);
      }
    }

    if (isExporting.value) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return PopupMenuButton<String>(
      icon: const Icon(Icons.download),
      tooltip: 'Export transactions',
      onSelected: onSelected,
      itemBuilder:
          (_) => const [
            PopupMenuItem(
              value: 'download',
              child: Row(
                children: [
                  Icon(Icons.download, size: 20),
                  SizedBox(width: 12),
                  Text('Download file'),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'email',
              child: Row(
                children: [
                  Icon(Icons.email_outlined, size: 20),
                  SizedBox(width: 12),
                  Text('Email'),
                ],
              ),
            ),
          ],
    );
  }
}

class _HubCard extends ConsumerWidget {
  final _HubTile tile;
  const _HubCard({required this.tile});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> open(String route) async {
      await context.push(route);
      ref.invalidate(endOfDayProvider);
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        border: Border.all(color: AppColors.border, width: 1.5),
        boxShadow: AppShadows.card,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => open(tile.route),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: tile.accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Icon(tile.icon, size: 28, color: tile.accent),
                ),
                const Gap(AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tile.label,
                        style: AppTextStyles.headingSm,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const Gap(2),
                      Text(
                        tile.description,
                        style: AppTextStyles.bodySm.copyWith(
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => open(tile.historyRoute),
                  icon: const Icon(Icons.history_rounded, size: 18),
                  label: const Text('History'),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The signed-in cashier's cash fund, with a way to fix a mistyped amount.
class _CashFundCard extends ConsumerWidget {
  const _CashFundCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drawers = ref.watch(openCashDrawersProvider).value ?? const <CashDrawer>[];
    final auth = ref.watch(authNotifierProvider);
    final me = auth is AuthAuthenticated ? auth.user : null;
    final money = NumberFormat('#,##0.00');

    Future<void> edit(CashDrawer drawer) async {
      // The starting cash sets the expected drawer, so every change needs a
      // supervisor or admin to sign off with their PIN.
      final authorized = await showDialog<RefundAuthResult>(
        context: context,
        builder: (_) => const RefundAuthDialog(
          title: 'Authorize cash fund correction',
          message: 'Enter a supervisor or admin PIN to change the starting cash.',
        ),
      );
      if (authorized == null || !context.mounted) return;
      final isOwn = drawer.cashierId == me?.id;
      final saved = await showCashFundDialog(
        context,
        correcting: drawer.startingCash,
        cashierId: drawer.cashierId,
        cashierName: isOwn ? null : drawer.cashierName,
      );
      if (saved == true && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cash fund updated')),
        );
      }
    }

    Widget row(String label, double value, {bool bold = false}) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: (bold ? AppTextStyles.labelLg : AppTextStyles.bodySm)
                      .copyWith(color: bold ? null : AppColors.textSecondary),
                ),
              ),
              Text(
                'PHP ${money.format(value)}',
                style: bold ? AppTextStyles.labelLg : AppTextStyles.bodySm,
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Starting cash (cash fund)', style: AppTextStyles.headingSm),
          if (drawers.isEmpty) ...[
            const Gap(4),
            Text(
              'No cash fund open. You will be asked for it on your next order.',
              style: AppTextStyles.bodySm.copyWith(color: AppColors.textSecondary),
            ),
          ],
          for (final drawer in drawers) ...[
            const Gap(AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${drawer.cashierId == me?.id ? 'You' : drawer.cashierName}'
                    ' · since ${DateFormat('MMM d, h:mm a').format(drawer.openedAt.toLocal())}',
                    style: AppTextStyles.labelMd,
                  ),
                ),
                TextButton(
                  onPressed: () => edit(drawer),
                  child: const Text('Edit'),
                ),
              ],
            ),
            row('Starting cash', drawer.startingCash),
            row('Cash sales', drawer.cashSales),
            if (drawer.cashRefunds > 0) row('Less: cash refunds', drawer.cashRefunds),
            row('Expected in drawer', drawer.expectedCash, bold: true),
          ],
          const Gap(AppSpacing.sm),
          Text(
            'Editing needs a supervisor or admin PIN. The cash fund closes when '
            'the cashier closes their Daily Report; the next order asks for a new one.',
            style: AppTextStyles.bodySm.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _EndOfDayCard extends ConsumerWidget {
  const _EndOfDayCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(endOfDayProvider).value;
    if (status == null) return const SizedBox.shrink();

    final steps = [
      _DayStep(
        done: status.unsyncedSales == 0,
        title:
            status.unsyncedSales == 0
                ? 'All sales synced'
                : '${status.unsyncedSales} sale${status.unsyncedSales == 1 ? '' : 's'} not synced yet',
        route: '/transactions',
      ),
      _DayStep(
        done: status.xDone,
        title: 'X-Reading closed today',
        route: '/cashier-accounting/x-reading',
      ),
      _DayStep(
        done: status.dailyDone,
        title: 'Daily Report closed today',
        route: '/cashier-accounting/daily-report',
      ),
      if (status.zDone != null)
        _DayStep(
          done: status.zDone!,
          title: 'Z-Reading closed today',
          route: '/cashier-accounting/z-reading',
        ),
    ];
    final left = steps.where((s) => !s.done).length;

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('End of day', style: AppTextStyles.headingSm),
          Text(
            left == 0
                ? 'Everything is closed for today.'
                : 'In order, top to bottom.',
            style: AppTextStyles.bodySm.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const Gap(AppSpacing.xs),
          for (final step in steps) _DayStepRow(step: step),
        ],
      ),
    );
  }
}

class _DayStep {
  final bool done;
  final String title;
  final String route;
  const _DayStep({
    required this.done,
    required this.title,
    required this.route,
  });
}

class _DayStepRow extends ConsumerWidget {
  final _DayStep step;
  const _DayStepRow({required this.step});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      onTap:
          step.done
              ? null
              : () async {
                await context.push(step.route);
                ref.invalidate(endOfDayProvider);
              },
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
        child: Row(
          children: [
            Icon(
              step.done
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked,
              color: step.done ? AppColors.success : AppColors.primary,
              size: 22,
            ),
            const Gap(AppSpacing.md),
            Expanded(
              child: Text(
                step.title,
                style: AppTextStyles.labelLg.copyWith(
                  color:
                      step.done
                          ? AppColors.textSecondary
                          : AppColors.textPrimary,
                ),
              ),
            ),
            if (!step.done)
              const Padding(
                padding: EdgeInsets.only(right: AppSpacing.sm),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
