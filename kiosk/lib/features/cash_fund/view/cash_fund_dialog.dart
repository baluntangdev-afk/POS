import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../styles/color_set.dart';
import '../../../theme/pos_design.dart';
import '../../../utils/decimal_input_formatter.dart';
import '../state/cash_fund_notifier.dart';

/// Blocking prompt asking the cashier to declare the cash in their drawer before they
/// start selling (the cash fund / beginning balance). Pops with `true` once saved, or
/// `false` if the cashier chooses to sign out instead.
Future<bool?> showCashFundDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const CashFundDialog(),
  );
}

class CashFundDialog extends HookConsumerWidget {
  const CashFundDialog({super.key});

  static const _denominations = [100, 500, 1000];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final formatter = useMemoized(DecimalInputFormatter.new);
    final saving = useState(false);
    final error = useState<String?>(null);
    useListenable(controller);

    double parsed() => double.tryParse(controller.text.replaceAll(',', '')) ?? 0;

    Future<void> submit() async {
      final amount = parsed();
      if (controller.text.trim().isEmpty) {
        error.value = 'Enter the starting cash (enter 0 if the drawer is empty).';
        return;
      }
      saving.value = true;
      error.value = null;
      try {
        await ref.read(cashFundProvider.notifier).open(amount);
        if (context.mounted) Navigator.of(context).pop(true);
      } catch (_) {
        error.value = 'Could not save the cash fund. Check the connection and try again.';
        saving.value = false;
      }
    }

    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: ColorSet.light,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.xl)),
        insetPadding: const EdgeInsets.all(POSSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(POSSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Start Your Shift',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: POSColors.textPrimary,
                  ),
                ),
                const SizedBox(height: POSSpacing.sm),
                const Text(
                  'Count the cash in your drawer and enter it below as your cash fund '
                  '(beginning balance).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: POSColors.textSecondary),
                ),
                const SizedBox(height: POSSpacing.lg),
                TextField(
                  controller: controller,
                  autofocus: true,
                  enabled: !saving.value,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [formatter, LengthLimitingTextInputFormatter(14)],
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    hintText: '0.00',
                    prefixText: '₱ ',
                    filled: true,
                    fillColor: Colors.white,
                    errorText: error.value,
                    enabledBorder: OutlineInputBorder(
                      borderSide: const BorderSide(color: POSColors.borderDefault),
                      borderRadius: BorderRadius.circular(POSRadius.md),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide: const BorderSide(color: ColorSet.primary, width: 1.5),
                      borderRadius: BorderRadius.circular(POSRadius.md),
                    ),
                  ),
                  onSubmitted: (_) => saving.value ? null : submit(),
                ),
                const SizedBox(height: POSSpacing.md),
                Row(
                  children: [
                    for (final value in _denominations) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: saving.value
                              ? null
                              : () {
                                  final next = parsed() + value;
                                  final text = next == next.roundToDouble()
                                      ? next.toStringAsFixed(0)
                                      : next.toString();
                                  controller.value = formatter.formatEditUpdate(
                                    controller.value,
                                    TextEditingValue(
                                      text: text,
                                      selection: TextSelection.collapsed(offset: text.length),
                                    ),
                                  );
                                },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(POSRadius.md),
                            ),
                          ),
                          child: Text('+$value', style: const TextStyle(fontSize: 18)),
                        ),
                      ),
                      const SizedBox(width: POSSpacing.sm),
                    ],
                    Expanded(
                      child: OutlinedButton(
                        onPressed: saving.value ? null : controller.clear,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          foregroundColor: ColorSet.danger,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(POSRadius.md),
                          ),
                        ),
                        child: const Text('Clear', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: POSSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: saving.value ? null : () => Navigator.of(context).pop(false),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(POSRadius.md),
                          ),
                        ),
                        child: const Text('Sign Out', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                    const SizedBox(width: POSSpacing.md),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: saving.value ? null : submit,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          backgroundColor: ColorSet.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(POSRadius.md),
                          ),
                        ),
                        child: saving.value
                            ? const SizedBox(
                                height: 24,
                                width: 24,
                                child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
                              )
                            : const Text('Start Shift', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
