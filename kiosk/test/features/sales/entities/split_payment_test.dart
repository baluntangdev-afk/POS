import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/features/sales/entities/payment.dart';

Decimal d(String v) => Decimal.parse(v);

void main() {
  group('SplitPayment', () {
    test('paidAmount is the sum of the parts and change only comes from cash parts', () {
      final split = SplitPayment(
        parts: [
          CashPayment(paidAmount: d('60'), cashReceived: d('100')),
          QRPayment(paidAmount: d('40'), referenceNumber: 'ABC', walletProvider: 'GCash'),
        ],
      );

      expect(split.paidAmount, d('100'));
      expect(split.cashReceived, d('100'));
      expect(split.change, d('40'));
    });

    test('requires at least two parts', () {
      expect(
        () => SplitPayment(parts: [CashPayment(paidAmount: d('10'), cashReceived: d('10'))]),
        throwsA(isA<AssertionError>()),
      );
    });

    test('cannot be nested', () {
      final inner = SplitPayment(
        parts: [
          CashPayment(paidAmount: d('10'), cashReceived: d('10')),
          CashPayment(paidAmount: d('10'), cashReceived: d('10')),
        ],
      );
      expect(
        () => SplitPayment(parts: [inner, CashPayment(paidAmount: d('10'), cashReceived: d('10'))]),
        throwsA(isA<AssertionError>()),
      );
    });
  });
}
