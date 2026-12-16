import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../../data/backend_api/schemas/payment_method_entry_dto.dart';
import '../../../styles/color_set.dart';
import '../../../theme/pos_design.dart';
import '../../../utils/decimal_formatter.dart';
import '../../../utils/decimal_input_formatter.dart';
import '../../../utils/windows_touch_keyboard.dart';
import '../entities/payment.dart';
import 'cash_payment_dialog.dart';
import 'reference_payment_dialog.dart';

/// Lets the cashier pay one sale with several tenders (e.g. part cash, part GCash).
///
/// The cashier enters the amount to collect for the next tender, picks the method, and
/// completes the usual cash / reference dialog for that partial amount. This repeats
/// until nothing is left to pay. Pops with a [SplitPayment] (at least two parts), or
/// `null` if cancelled.
Future<SplitPayment?> showSplitPaymentDialog(
  BuildContext context, {
  required Decimal totalDue,
  required List<PaymentMethodEntryDto> methods,
  SplitPayment? initial,
}) {
  return showDialog<SplitPayment>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SplitPaymentDialog(totalDue: totalDue, methods: methods, initial: initial),
  ).whenComplete(WindowsTouchKeyboard.dismiss);
}

String _partLabel(Payment part) {
  return switch (part) {
    CashPayment() => 'Cash',
    CardPayment(:final cardNumber) => 'Card (${cardNumber.isEmpty ? '----' : cardNumber})',
    QRPayment(:final walletProvider) => walletProvider,
    SplitPayment() => 'Split',
    ZeroPayment() => 'Zero',
  };
}

String? _partDetail(Payment part) {
  return switch (part) {
    CashPayment(:final cashReceived, :final change) =>
      'Received ${cashReceived.pesoFormatted} · Change ${change.pesoFormatted}',
    CardPayment(:final referenceNumber) => 'Ref: $referenceNumber',
    QRPayment(:final referenceNumber) => 'Ref: $referenceNumber',
    _ => null,
  };
}

class _SplitPaymentDialog extends HookWidget {
  const _SplitPaymentDialog({required this.totalDue, required this.methods, required this.initial});

  final Decimal totalDue;
  final List<PaymentMethodEntryDto> methods;
  final SplitPayment? initial;

  @override
  Widget build(BuildContext context) {
    final parts = useState<List<Payment>>(List.of(initial?.parts ?? const <Payment>[]));
    final amountController = useTextEditingController();
    final formatter = useMemoized(DecimalInputFormatter.new);
    final error = useState<String?>(null);
    useListenable(amountController);

    final paid = parts.value.fold(Decimal.zero, (sum, part) => sum + part.paidAmount);
    final remaining = totalDue - paid;
    final isFullyPaid = remaining <= Decimal.zero;
    final canApply = isFullyPaid && parts.value.length >= 2;

    // Default the next tender to whatever is still owed.
    final remainingText = remaining > Decimal.zero ? remaining.toStringAsFixed(2) : '';
    useEffect(() {
      amountController.text = remainingText;
      return null;
    }, [remainingText]);

    Decimal? parsedAmount() => Decimal.tryParse(amountController.text.replaceAll(',', '').trim());

    Future<void> addTender(PaymentMethodEntryDto entry) async {
      final amount = parsedAmount();
      if (amount == null || amount <= Decimal.zero) {
        error.value = 'Enter the amount to collect with this payment.';
        return;
      }
      if (amount > remaining) {
        error.value = 'That is more than the remaining ${remaining.pesoFormatted}.';
        return;
      }
      error.value = null;

      final Payment? result;
      if (entry.paymentMethod == 'Cash') {
        result = await showCashPaymentDialog(context, collectibleAmount: amount);
      } else {
        result = await showReferencePaymentDialog(context, entry: entry, collectibleAmount: amount);
      }
      if (result != null) {
        parts.value = [...parts.value, result];
      }
    }

    String methodName(PaymentMethodEntryDto entry) {
      final name = entry.paymentMethodName;
      if (name != null && name.isNotEmpty) return name;
      return entry.paymentMethod;
    }

    return Dialog(
      backgroundColor: ColorSet.light,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.xl)),
      insetPadding: const EdgeInsets.all(POSSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(POSSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Split Payment',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: POSColors.textPrimary,
                ),
              ),
              const SizedBox(height: POSSpacing.md),
              _AmountRow(label: 'Order total', value: totalDue.pesoFormatted),
              _AmountRow(label: 'Paid so far', value: paid.pesoFormatted),
              _AmountRow(
                label: 'Remaining',
                value: (isFullyPaid ? Decimal.zero : remaining).pesoFormatted,
                emphasize: true,
              ),
              const SizedBox(height: POSSpacing.md),
              if (parts.value.isNotEmpty) ...[
                for (var i = 0; i < parts.value.length; i++)
                  _PartTile(
                    payment: parts.value[i],
                    onRemove: () {
                      parts.value = [...parts.value]..removeAt(i);
                      error.value = null;
                    },
                  ),
                const SizedBox(height: POSSpacing.md),
              ],
              if (!isFullyPaid) ...[
                const Text(
                  'Amount to collect with the next payment',
                  style: TextStyle(fontSize: 14, color: POSColors.textSecondary),
                ),
                const SizedBox(height: POSSpacing.xs),
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [formatter, LengthLimitingTextInputFormatter(14)],
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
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
                ),
                const SizedBox(height: POSSpacing.md),
                const Text(
                  'Pay it with',
                  style: TextStyle(fontSize: 14, color: POSColors.textSecondary),
                ),
                const SizedBox(height: POSSpacing.xs),
                Wrap(
                  spacing: POSSpacing.sm,
                  runSpacing: POSSpacing.sm,
                  children: [
                    for (final entry in methods)
                      OutlinedButton(
                        onPressed: () => addTender(entry),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(140, 52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(POSRadius.md),
                          ),
                        ),
                        child: Text(methodName(entry), style: const TextStyle(fontSize: 16)),
                      ),
                  ],
                ),
                const SizedBox(height: POSSpacing.md),
              ],
              if (isFullyPaid && parts.value.length < 2)
                const Padding(
                  padding: EdgeInsets.only(bottom: POSSpacing.md),
                  child: Text(
                    'A split payment needs at least two payments. Remove the payment and '
                    'enter a smaller amount for the first one.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: ColorSet.danger),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(POSRadius.md),
                        ),
                      ),
                      child: const Text('Cancel', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                  const SizedBox(width: POSSpacing.md),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed:
                          canApply
                              ? () => Navigator.of(context).pop(SplitPayment(parts: parts.value))
                              : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        backgroundColor: ColorSet.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(POSRadius.md),
                        ),
                      ),
                      child: const Text('Apply Split', style: TextStyle(fontSize: 18)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({required this.label, required this.value, this.emphasize = false});

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: emphasize ? 22 : 16,
      fontWeight: emphasize ? FontWeight.w800 : FontWeight.w500,
      color: emphasize ? ColorSet.primary : POSColors.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(label, style: style), Text(value, style: style)],
      ),
    );
  }
}

class _PartTile extends StatelessWidget {
  const _PartTile({required this.payment, required this.onRemove});

  final Payment payment;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final detail = _partDetail(payment);
    return Container(
      margin: const EdgeInsets.only(bottom: POSSpacing.xs),
      padding: const EdgeInsets.symmetric(horizontal: POSSpacing.md, vertical: POSSpacing.sm),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(POSRadius.md),
        border: Border.all(color: POSColors.borderDefault),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _partLabel(payment),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                if (detail != null)
                  Text(
                    detail,
                    style: const TextStyle(fontSize: 13, color: POSColors.textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          Text(
            payment.paidAmount.pesoFormatted,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded, color: ColorSet.danger),
          ),
        ],
      ),
    );
  }
}
