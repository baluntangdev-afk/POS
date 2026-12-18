import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/ordering/entities/sale_payment.dart';
import 'package:mobile/features/ordering/state/ordering_notifier.dart';

void main() {
  group('validateSplitPayments', () {
    test('accepts tenders that add up to the total', () {
      expect(
        validateSplitPayments(100, const [
          SalePayment(method: 'cash', amountPaid: 40, cashReceived: 40),
          SalePayment(method: 'GCash', amountPaid: 60, cashReceived: 60, reference: 'r1'),
        ]),
        isNull,
      );
    });

    test('rejects an empty list and under/over payment', () {
      expect(validateSplitPayments(100, const []), isNotNull);
      expect(
        validateSplitPayments(100, const [
          SalePayment(method: 'cash', amountPaid: 30, cashReceived: 30),
        ]),
        isNotNull,
      );
    });

    test('rejects cash received below the amount it covers', () {
      expect(
        validateSplitPayments(50, const [
          SalePayment(method: 'cash', amountPaid: 50, cashReceived: 20),
        ]),
        isNotNull,
      );
    });
  });

  group('receiptPaymentLines', () {
    test('uses Cash / Change for a single cash tender', () {
      final lines = receiptPaymentLines(const [
        SalePayment(method: 'cash', amountPaid: 100, cashReceived: 150),
      ]);
      expect(lines, hasLength(2));
      expect(lines[0].method, 'cash');
      expect(lines[0].amount, 150);
      expect(lines[1].isChange, isTrue);
      expect(lines[1].amount, 50);
    });

    test('lists each tender and total change for a split', () {
      final lines = receiptPaymentLines(const [
        SalePayment(method: 'cash', amountPaid: 40, cashReceived: 50),
        SalePayment(method: 'GCash', amountPaid: 60, cashReceived: 60, reference: 'r1'),
      ]);
      final tenders = lines.where((l) => !l.isChange).toList();
      expect(tenders, hasLength(2));
      expect(tenders[0].amount, 50, reason: 'cash shows the amount handed over');
      expect(tenders[1].amount, 60);
      expect(lines.where((l) => l.isChange).single.amount, 10);
    });
  });
}
