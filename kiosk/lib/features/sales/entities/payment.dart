import 'package:dart_mappable/dart_mappable.dart';
import 'package:decimal/decimal.dart';

part 'payment.mapper.dart';

@MappableClass()
sealed class Payment with PaymentMappable {
  const Payment({
    this.id = '', // Empty string means payment was not recorded yet.
    required this.paidAmount,
  });

  final String id;
  final Decimal paidAmount;
}

@MappableClass()
class CashPayment extends Payment with CashPaymentMappable {
  const CashPayment({super.id, required super.paidAmount, required this.cashReceived})
    : assert(
        cashReceived >= paidAmount,
        'Cash received must be greater than or equal to paid amount.',
      );

  final Decimal cashReceived;

  Decimal get change => cashReceived - paidAmount;
}

@MappableClass()
class CardPayment extends Payment with CardPaymentMappable {
  const CardPayment({
    super.id,
    required super.paidAmount,
    required this.referenceNumber,
    required this.cardType,
    required this.cardNumber,
    this.cardHolder,
  }) : assert(cardNumber.length == 4, 'Card number must only include the last 4 digits.');

  final String referenceNumber;
  final String cardType;
  final String cardNumber;
  final String? cardHolder;
}

@MappableClass()
class QRPayment extends Payment with QRPaymentMappable {
  const QRPayment({
    super.id,
    required super.paidAmount,
    required this.referenceNumber,
    required this.walletProvider,
  });

  final String referenceNumber;
  final String walletProvider;
}

/// One sale paid with several tenders (e.g. part cash, part GCash).
///
/// [paidAmount] is the sum of the parts' paid amounts, i.e. the order total that was
/// covered. Each part keeps its own tender details (cash received/change, references).
@MappableClass()
class SplitPayment extends Payment with SplitPaymentMappable {
  SplitPayment({super.id, required this.parts})
    : assert(parts.length >= 2, 'A split payment needs at least two payments.'),
      assert(parts.every((part) => part is! SplitPayment), 'Split payments cannot be nested.'),
      super(paidAmount: parts.fold(Decimal.zero, (sum, part) => sum + part.paidAmount));

  final List<Payment> parts;

  /// Cash handed over by the customer across all cash parts.
  Decimal get cashReceived =>
      parts.whereType<CashPayment>().fold(Decimal.zero, (sum, part) => sum + part.cashReceived);

  /// Change given back across all cash parts.
  Decimal get change =>
      parts.whereType<CashPayment>().fold(Decimal.zero, (sum, part) => sum + part.change);
}

@MappableClass()
class ZeroPayment extends Payment with ZeroPaymentMappable {
  ZeroPayment({super.id}) : super(paidAmount: Decimal.zero);
}
