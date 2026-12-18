class SalePayment {
  final String method; // 'cash' | 'card' | 'ewallet' | a configured label
  final double amountPaid; // amount applied to the sale by this tender
  final double cashReceived; // cash handed over (cash tenders only)
  final String? reference;

  const SalePayment({
    required this.method,
    required this.amountPaid,
    required this.cashReceived,
    this.reference,
  });

  bool get isCash => method == 'cash';

  double get change => (cashReceived - amountPaid).clamp(0.0, double.infinity);
}

/// Payment id stored for a configured method label; "Cash" in any casing is
/// the drawer's cash method, everything else keeps its label.
String paymentMethodIdForLabel(String label) =>
    label.trim().toLowerCase() == 'cash' ? 'cash' : label;

/// One row under the totals of a receipt.
class PaymentLine {
  const PaymentLine.tender({
    required String this.method,
    required this.amount,
    this.reference,
  }) : isChange = false;

  const PaymentLine.change(this.amount)
      : method = null,
        reference = null,
        isChange = true;

  /// Null for the change row.
  final String? method;
  final double amount;
  final String? reference;
  final bool isChange;
}

/// Rows to print or show for a sale's tenders.
///
/// A single cash tender keeps the classic "Cash / Change" rows. A single
/// non-cash tender shows its amount and reference. A split payment lists every
/// tender (cash at the amount handed over, others at the amount they covered),
/// followed by the total change given.
List<PaymentLine> receiptPaymentLines(List<SalePayment> payments) {
  if (payments.isEmpty) return const [];
  if (payments.length == 1) {
    final p = payments.first;
    if (p.isCash) {
      return [
        PaymentLine.tender(method: 'cash', amount: p.cashReceived),
        PaymentLine.change(p.change),
      ];
    }
    return [
      PaymentLine.tender(method: p.method, amount: p.amountPaid, reference: p.reference),
    ];
  }
  final lines = <PaymentLine>[
    for (final p in payments)
      PaymentLine.tender(
        method: p.method,
        amount: p.isCash ? p.cashReceived : p.amountPaid,
        reference: p.reference,
      ),
  ];
  final totalChange = payments.fold(0.0, (sum, p) => sum + p.change);
  if (totalChange > 0) lines.add(PaymentLine.change(totalChange));
  return lines;
}
