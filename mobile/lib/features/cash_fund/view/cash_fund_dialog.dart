import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../state/cash_fund_notifier.dart';

/// Blocking prompt for the cash fund (beginning balance): the cash counted in
/// the drawer before the shift starts. Pops `true` once saved, `false` if the
/// cashier backs out. With [correcting] set, edits the open fund's amount —
/// [cashierId]'s fund when given, else the signed-in cashier's.
Future<bool?> showCashFundDialog(
  BuildContext context, {
  double? correcting,
  int? cashierId,
  String? cashierName,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CashFundDialog(
      correcting: correcting,
      cashierId: cashierId,
      cashierName: cashierName,
    ),
  );
}

class CashFundDialog extends HookConsumerWidget {
  const CashFundDialog({super.key, this.correcting, this.cashierId, this.cashierName});

  /// Current amount of the open fund when fixing a mistyped count.
  final double? correcting;

  /// Whose fund is corrected; null means the signed-in cashier's.
  final int? cashierId;
  final String? cashierName;

  static const _quickAmounts = [0, 500, 1000, 2000];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editing = correcting != null;
    final controller = useTextEditingController(
      text: editing ? correcting!.toStringAsFixed(2) : '',
    );
    final saving = useState(false);
    final error = useState<String?>(null);

    Future<void> submit() async {
      final text = controller.text.trim().replaceAll(',', '');
      final amount = double.tryParse(text);
      if (text.isEmpty || amount == null || amount < 0) {
        error.value = 'Enter the starting cash (enter 0 if the drawer is empty).';
        return;
      }
      saving.value = true;
      error.value = null;
      try {
        final notifier = ref.read(cashFundProvider.notifier);
        await (editing ? notifier.correct(amount, cashierId: cashierId) : notifier.open(amount));
        if (context.mounted) Navigator.of(context).pop(true);
      } catch (_) {
        error.value = 'Could not save the cash fund. Try again.';
        saving.value = false;
      }
    }

    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(
          !editing
              ? 'Start your shift'
              : cashierName == null
                  ? 'Correct cash fund'
                  : 'Correct cash fund - $cashierName',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                editing
                    ? 'Enter the cash that was actually in the drawer when the '
                        'shift started.'
                    : 'Count the cash in your drawer and enter it as your cash fund '
                        '(beginning balance). It is shown on your X-Reading and Daily '
                        'Report.',
                style: AppTextStyles.bodyMd.copyWith(color: AppColors.textSecondary),
              ),
              const Gap(AppSpacing.md),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Starting cash',
                  prefixText: 'PHP ',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => submit(),
              ),
              const Gap(AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final amount in _quickAmounts)
                    ActionChip(
                      label: Text(amount == 0 ? 'No cash' : '$amount'),
                      onPressed: () => controller.text = '$amount',
                    ),
                ],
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
          TextButton(
            onPressed: saving.value ? null : () => Navigator.of(context).pop(false),
            child: Text(editing ? 'Cancel' : 'Not now'),
          ),
          FilledButton(
            onPressed: saving.value ? null : submit,
            child: saving.value
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(editing ? 'Save' : 'Start shift'),
          ),
        ],
      ),
    );
  }
}
