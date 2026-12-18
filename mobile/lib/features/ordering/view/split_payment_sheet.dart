import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../entities/sale_payment.dart';

double _round2(double value) => (value * 100).round() / 100;

/// Lets the cashier settle one sale with several tenders, e.g. part cash and
/// part GCash. Returns the tenders once they add up to [total], or null if the
/// cashier cancelled.
Future<List<SalePayment>?> showSplitPaymentSheet(
  BuildContext context, {
  required double total,
  required List<PaymentMethodsTableData> methods,
}) {
  return showModalBottomSheet<List<SalePayment>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppSpacing.radiusXl)),
    ),
    builder: (_) => _SplitPaymentSheet(total: total, methods: methods),
  );
}

class _SplitPaymentSheet extends HookWidget {
  const _SplitPaymentSheet({required this.total, required this.methods});

  final double total;
  final List<PaymentMethodsTableData> methods;

  @override
  Widget build(BuildContext context) {
    final payments = useState<List<SalePayment>>(const []);
    final paid = _round2(payments.value.fold(0.0, (s, p) => s + p.amountPaid));
    final remaining = _round2(total - paid);
    final settled = remaining <= 0.004;

    Future<void> addPayment(String label) async {
      final isCash = paymentMethodIdForLabel(label) == 'cash';
      // One dialog collects everything for this tender (amount, plus cash
      // received or the reference), so nothing is asked twice.
      final tender = await showDialog<SalePayment>(
        context: context,
        builder: (_) => _TenderDialog(
          label: label,
          isCash: isCash,
          remaining: remaining,
        ),
      );
      if (tender == null) return;
      payments.value = [...payments.value, tender];
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
                  ),
                ),
              ),
              Text(
                'Split Payment',
                style: AppTextStyles.headingLg,
                textAlign: TextAlign.center,
              ),
              const Gap(AppSpacing.md),
              _SummaryRow(label: 'Total due', amount: total),
              _SummaryRow(label: 'Paid so far', amount: paid),
              _SummaryRow(label: 'Remaining', amount: remaining, emphasize: true),
              const Gap(AppSpacing.md),
              for (var i = 0; i < payments.value.length; i++)
                _PaymentTile(
                  payment: payments.value[i],
                  onRemove: () {
                    final next = [...payments.value]..removeAt(i);
                    payments.value = next;
                  },
                ),
              if (!settled) ...[
                const Gap(AppSpacing.sm),
                Text(
                  'ADD A PAYMENT',
                  style: AppTextStyles.labelMd.copyWith(
                    color: AppColors.textSecondary,
                    letterSpacing: 0.8,
                  ),
                ),
                const Gap(AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final m in methods)
                      OutlinedButton(
                        onPressed: () => addPayment(m.label),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                        ),
                        child: Text(m.label),
                      ),
                  ],
                ),
              ],
              const Gap(AppSpacing.lg),
              FilledButton(
                onPressed: settled ? () => Navigator.of(context).pop(payments.value) : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, AppSpacing.touchPreferred),
                ),
                child: Text(
                  settled
                      ? 'Confirm Payment'
                      : 'PHP ${remaining.toStringAsFixed(2)} still to pay',
                ),
              ),
              const Gap(AppSpacing.sm),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TenderDialog extends HookWidget {
  const _TenderDialog({
    required this.label,
    required this.isCash,
    required this.remaining,
  });

  final String label;
  final bool isCash;
  final double remaining;

  @override
  Widget build(BuildContext context) {
    final amountController = useTextEditingController(text: remaining.toStringAsFixed(2));
    final receivedController = useTextEditingController(text: remaining.toStringAsFixed(2));
    final referenceController = useTextEditingController();
    // Cash received follows the amount until the cashier edits it themselves.
    final receivedEdited = useState(false);
    final error = useState<String?>(null);

    void submit() {
      final value = double.tryParse(amountController.text.trim());
      if (value == null || value <= 0) {
        error.value = 'Enter an amount above zero.';
        return;
      }
      final amount = _round2(value);
      if (amount > remaining + 0.004) {
        error.value = 'That is more than the remaining PHP ${remaining.toStringAsFixed(2)}.';
        return;
      }
      if (isCash) {
        final received = _round2(double.tryParse(receivedController.text.trim()) ?? 0);
        if (received + 0.004 < amount) {
          error.value = 'Cash received is less than PHP ${amount.toStringAsFixed(2)}.';
          return;
        }
        Navigator.of(context).pop(
          SalePayment(method: 'cash', amountPaid: amount, cashReceived: received),
        );
      } else {
        final reference = referenceController.text.trim();
        if (reference.isEmpty) {
          error.value = 'Enter the reference number.';
          return;
        }
        Navigator.of(context).pop(
          SalePayment(
            method: label,
            amountPaid: amount,
            cashReceived: amount,
            reference: reference,
          ),
        );
      }
    }

    const amountFormatter = r'^\d*\.?\d{0,2}';
    return AlertDialog(
      title: Text('$label payment'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Remaining: PHP ${remaining.toStringAsFixed(2)}',
              style: AppTextStyles.bodyMd.copyWith(color: AppColors.textSecondary),
            ),
            const Gap(AppSpacing.md),
            TextField(
              controller: amountController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(amountFormatter))],
              decoration: const InputDecoration(
                labelText: 'Amount to pay with this method',
                prefixText: 'PHP ',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) {
                error.value = null;
                if (isCash && !receivedEdited.value) receivedController.text = v;
              },
              textInputAction: TextInputAction.next,
            ),
            const Gap(AppSpacing.md),
            if (isCash)
              TextField(
                controller: receivedController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(amountFormatter))],
                decoration: const InputDecoration(
                  labelText: 'Cash received from customer',
                  helperText: 'Only change this if the customer hands over more.',
                  prefixText: 'PHP ',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  receivedEdited.value = true;
                  error.value = null;
                },
                onSubmitted: (_) => submit(),
              )
            else
              TextField(
                controller: referenceController,
                decoration: const InputDecoration(
                  labelText: 'Reference number',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => error.value = null,
                onSubmitted: (_) => submit(),
              ),
            if (error.value != null) ...[
              const Gap(AppSpacing.sm),
              Text(
                error.value!,
                style: AppTextStyles.bodySm.copyWith(color: AppColors.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: submit, child: const Text('Add')),
      ],
    );
  }
}
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.amount, this.emphasize = false});

  final String label;
  final double amount;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final style = emphasize
        ? AppTextStyles.headingSm.copyWith(color: AppColors.primary)
        : AppTextStyles.bodyMd;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text('PHP ${amount.toStringAsFixed(2)}', style: style),
        ],
      ),
    );
  }
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile({required this.payment, required this.onRemove});

  final SalePayment payment;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final detail = payment.isCash
        ? 'Cash received PHP ${payment.cashReceived.toStringAsFixed(2)}'
            '${payment.change > 0 ? ' · Change PHP ${payment.change.toStringAsFixed(2)}' : ''}'
        : 'Ref: ${payment.reference}';
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${payment.isCash ? 'Cash' : payment.method} · '
                  'PHP ${payment.amountPaid.toStringAsFixed(2)}',
                  style: AppTextStyles.labelLg.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  detail,
                  style: AppTextStyles.bodySm.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Remove',
          ),
        ],
      ),
    );
  }
}
