import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/database/app_database.dart';
import 'package:mobile/core/services/receipt_print_document.dart';
import 'package:mobile/core/services/report_print_document.dart';
import 'package:mobile/features/cashier_accounting/x_reading/entities/x_reading_data.dart';
import 'package:mobile/features/cashier_accounting/z_reading/entities/z_reading_data.dart';
import 'package:mobile/features/live_orders/entities/order_event.dart';
import 'package:mobile/features/reports/entities/report_data.dart';
import 'package:mobile/features/reports/online_orders_ledger_builder.dart';

OrderEvent _order(
  String id, {
  required DateTime createdAt,
  num total = 100,
  String status = 'pending',
  OrderEventType type = OrderEventType.created,
  String? source,
  String? paymentStatus,
  String? paymentProvider,
  String? paymentMethod,
  String? paymentReference,
}) {
  return OrderEvent(
    eventId: id,
    type: type,
    data: OrderData.fromJson({
      'id': id,
      'status': status,
      'total': total,
      'created_at': createdAt.toIso8601String(),
      'updated_at': createdAt.toIso8601String(),
      'source': source,
      'payment_status': paymentStatus,
      'payment_provider': paymentProvider,
      'payment_method': paymentMethod,
      'payment_reference': paymentReference,
    }),
  );
}

OrderEvent _paidQr(String id, DateTime at, {num total = 100, String ref = '581209', String method = 'gcash'}) =>
    _order(id,
        createdAt: at,
        total: total,
        source: 'qr_table',
        paymentStatus: 'paid',
        paymentProvider: 'maya',
        paymentMethod: method,
        paymentReference: ref);

final _from = DateTime.utc(2026, 8, 1, 0);
final _to = DateTime.utc(2026, 8, 1, 23, 59);
final _noon = DateTime.utc(2026, 8, 1, 12);

void main() {
  group('buildOnlineOrdersLedger', () {
    test('lists paid QR orders and Cartivo orders, oldest first, with the totals', () {
      final ledger = buildOnlineOrdersLedger([
        _order('ORD-CARTIVO-1', createdAt: _noon.add(const Duration(hours: 2)), total: 250),
        _paidQr('QR-AAAAAAAA', _noon, total: 120),
      ], from: _from, to: _to);

      expect(ledger.entries.map((e) => e.orderId), ['QR-AAAAAAAA', 'ORD-CARTIVO-1']);
      expect(ledger.count, 2);
      expect(ledger.total, 370);
      final qr = ledger.entries.first;
      expect(qr.isQr, isTrue);
      expect(qr.description, 'QR GCash #581209');
      expect(ledger.entries.last.description, 'Cartivo #ORD-CARTIVO-1');
    });

    test('leaves out unpaid, test-payment, cancelled and out-of-period orders', () {
      final ledger = buildOnlineOrdersLedger([
        _order('QR-UNPAID00',
            createdAt: _noon, source: 'qr_table', paymentStatus: 'unpaid', paymentProvider: 'maya'),
        _order('QR-TESTPAY0',
            createdAt: _noon, source: 'qr_table', paymentStatus: 'paid', paymentProvider: 'test'),
        _order('QR-CANCELLED',
            createdAt: _noon,
            status: 'cancelled',
            type: OrderEventType.cancelled,
            source: 'qr_table',
            paymentStatus: 'paid',
            paymentProvider: 'maya'),
        _order('ORD-CANCELLED', createdAt: _noon, status: 'cancelled'),
        _paidQr('QR-YESTERDAY', _from.subtract(const Duration(minutes: 1))),
        _paidQr('QR-TOMORROW0', _to.add(const Duration(minutes: 1))),
        _paidQr('QR-GOOD0000', _noon),
      ], from: _from, to: _to);

      expect(ledger.entries.map((e) => e.orderId), ['QR-GOOD0000']);
    });

    test('an order with no Maya reference is labelled by its order id', () {
      final ledger = buildOnlineOrdersLedger([
        _order('QR-NOREF000',
            createdAt: _noon,
            source: 'qr_table',
            paymentStatus: 'paid',
            paymentProvider: 'maya',
            paymentMethod: 'qrph'),
      ], from: _from, to: _to);
      expect(ledger.entries.single.description, 'QR QR Ph #QR-NOREF000');
    });
  });

  group('OnlineOrdersLedger JSON', () {
    test('round-trips through encode / decode', () {
      final ledger = buildOnlineOrdersLedger([
        _paidQr('QR-AAAAAAAA', _noon, total: 75.5),
        _order('ORD-1', createdAt: _noon.add(const Duration(minutes: 5)), total: 20),
      ], from: _from, to: _to);
      final back = OnlineOrdersLedger.decode(OnlineOrdersLedger.encode(ledger));
      expect(back.count, 2);
      expect(back.total, 95.5);
      expect(back.entries.first.reference, '581209');
      expect(back.entries.first.method, 'gcash');
      expect(back.entries.last.source, 'cartivo');
    });

    test('an old row, empty or unreadable value decodes to an empty ledger', () {
      expect(OnlineOrdersLedger.decode('[]').isEmpty, isTrue);
      expect(OnlineOrdersLedger.decode(null).isEmpty, isTrue);
      expect(OnlineOrdersLedger.decode('').isEmpty, isTrue);
      expect(OnlineOrdersLedger.decode('not json').isEmpty, isTrue);
    });
  });

  group('loadOnlineOrdersLedger / closed readings', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> save(OrderEvent e, String storeId) => db.orderEventsDao.upsertOrder(
          orderId: e.data.id,
          storeId: storeId,
          eventType: e.type.name,
          payload: jsonEncode(e.data.toJson()),
        );

    test('reads the store\'s saved orders only, and nothing without a store id', () async {
      await save(_paidQr('QR-MINE0000', _noon), 'S1');
      await save(_paidQr('QR-OTHER000', _noon), 'S2');

      final mine = await loadOnlineOrdersLedger(db, storeId: 'S1', from: _from, to: _to);
      expect(mine.entries.map((e) => e.orderId), ['QR-MINE0000']);
      expect((await loadOnlineOrdersLedger(db, storeId: null, from: _from, to: _to)).isEmpty, isTrue);
      expect((await loadOnlineOrdersLedger(db, storeId: '', from: _from, to: _to)).isEmpty, isTrue);
    });

    test('a closed X-Reading keeps its online orders', () async {
      final cashierId = await db.into(db.usersTable).insert(
            UsersTableCompanion.insert(name: 'Ana', role: 'user', pinHash: 'x'),
          );
      final ledger = buildOnlineOrdersLedger([_paidQr('QR-AAAAAAAA', _noon, total: 60)], from: _from, to: _to);

      final id = await db.cashierAccountingDao.closeXReading(
        cashierId: cashierId,
        cashierName: 'Ana',
        periodStart: _from,
        periodEnd: _to,
        totalSales: 100,
        transactionCount: 1,
        voidedCount: 0,
        refundedCount: 0,
        paymentBreakdownJson: '[]',
        topProductsJson: '[]',
        discountsJson: '[]',
        totalDiscounts: 0,
        vatableSales: 0,
        vatAmount: 0,
        vatExemptSales: 0,
        averageSale: 0,
        highestSale: 0,
        lowestSale: 0,
        cashCollected: 0,
        paymentLedgersJson: '[]',
        generatedAt: _to,
        onlineOrdersJson: OnlineOrdersLedger.encode(ledger),
      );
      final row = (await db.cashierAccountingDao.getXReadingById(id))!;
      final back = OnlineOrdersLedger.decode(row.onlineOrdersJson);
      expect(back.count, 1);
      expect(back.total, 60);
    });
  });

  group('printed readings', () {
    final ledger = buildOnlineOrdersLedger([
      _paidQr('QR-AAAAAAAA', _noon, total: 120),
      _order('ORD-1', createdAt: _noon.add(const Duration(minutes: 30)), total: 80),
    ], from: _from, to: _to);

    List<String> texts(List<PrintInstruction> ins) =>
        ins.whereType<PrintText>().map((t) => t.text).toList();

    XReadingData x(OnlineOrdersLedger l) => XReadingData(
          id: null,
          cashierName: 'Jane',
          periodStart: _from,
          periodEnd: _to,
          generatedAt: _to,
          totalSales: 1000,
          transactionCount: 10,
          voidedCount: 0,
          refundedCount: 0,
          paymentBreakdown: const [],
          topProducts: const [],
          paymentLedgers: const [],
          discounts: const [],
          totalDiscounts: 0,
          vatableSales: 0,
          vatAmount: 0,
          vatExemptSales: 0,
          averageSale: 0,
          highestSale: 0,
          lowestSale: 0,
          cashCollected: 1000,
          onlineOrders: l,
        );

    ZReadingData z(OnlineOrdersLedger l) => ZReadingData(
          id: 1,
          zCounter: 1,
          periodStart: _from,
          periodEnd: _to,
          generatedAt: _to,
          closedByName: 'Jane',
          authorizedByName: 'Mike',
          beginningBalance: 0,
          endingBalance: 1000,
          totalSales: 1000,
          vatableSales: 0,
          vatAmount: 0,
          vatExemptSales: 0,
          transactionCount: 10,
          completedCount: 10,
          voidedCount: 0,
          refundedCount: 0,
          discountTotal: 0,
          cashCollected: 1000,
          totalQtySold: 10,
          paymentBreakdown: const [],
          paymentLedgers: const [],
          salesByCashier: const [],
          discounts: const [],
          onlineOrders: l,
        );

    test('X and Z readings print an Online orders section with refs and a total', () {
      for (final printed in [
        texts(XReadingPrintDocument.build(x(ledger))),
        texts(ZReadingPrintDocument.build(z(ledger))),
      ]) {
        expect(printed, contains('ONLINE ORDERS (NOT IN SALES)'));
        expect(printed.any((t) => t.contains('QR GCash #581209')), isTrue);
        expect(printed.any((t) => t.contains('Cartivo #ORD-1')), isTrue);
        expect(printed, contains('Total ONLINE [2]'));
        expect(printed, contains('PHP 200.00'));
      }
    });

    test('nothing is printed when there were no online orders, and sales totals never change', () {
      final none = texts(XReadingPrintDocument.build(x(const OnlineOrdersLedger.empty())));
      expect(none.any((t) => t.contains('ONLINE')), isFalse);
      expect(texts(ZReadingPrintDocument.build(z(const OnlineOrdersLedger.empty()))).any((t) => t.contains('ONLINE')),
          isFalse);

      // The sales figures are identical with or without online orders.
      final withOnline = texts(XReadingPrintDocument.build(x(ledger)));
      expect(withOnline.where((t) => t == 'PHP 1000.00').length, none.where((t) => t == 'PHP 1000.00').length);
    });

    test('withAuthorizer keeps the online orders', () {
      expect(z(ledger).withAuthorizer('Boss').onlineOrders.count, 2);
    });
  });
}
