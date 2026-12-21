import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/live_orders/entities/order_event.dart';

Map<String, dynamic> _wireEvent({String eventType = 'order.created'}) => {
  'event_id': 'evt_test-1',
  'event_type': eventType,
  'data': {
    'id': 'ord_1',
    'customer_id': 'guest_1',
    'customer_name': null,
    'customer_email': null,
    'status': 'pending',
    'total': 100,
    'currency': 'PHP',
    'district_id': 'dist_1',
    'district_name': 'District One',
    'fulfillment_type': 'on_site',
    'facility_id': 'fac_1',
    'facility_name': 'Table 1',
    'created_at': '2026-08-21T06:35:14.918Z',
    'updated_at': '2026-08-21T06:35:14.918Z',
    'items': [
      {'product_id': 'item_1', 'product_name': 'Item', 'quantity': 1, 'price': 100},
    ],
    'merchant_id': 'merch_1',
  },
};

void main() {
  group('OrderEvent.fromWireJson', () {
    test('parses a valid order.created event', () {
      final event = OrderEvent.fromWireJson(_wireEvent());

      expect(event, isNotNull);
      expect(event!.eventId, 'evt_test-1');
      expect(event.type, OrderEventType.created);
      expect(event.data.id, 'ord_1');
      expect(event.data.total, 100);
      expect(event.data.fulfillmentType, FulfillmentType.onSite);
    });

    test('parses order.updated and order.cancelled', () {
      expect(OrderEvent.fromWireJson(_wireEvent(eventType: 'order.updated'))!.type, OrderEventType.updated);
      expect(OrderEvent.fromWireJson(_wireEvent(eventType: 'order.cancelled'))!.type, OrderEventType.cancelled);
    });

    test('returns null for an unrecognized event_type', () {
      expect(OrderEvent.fromWireJson(_wireEvent(eventType: 'payment.captured')), isNull);
    });

    test('returns null when data is malformed instead of throwing', () {
      final broken = _wireEvent();
      broken['data'] = {'not': 'a valid order payload'};

      expect(OrderEvent.fromWireJson(broken), isNull);
    });

    test('ignores extra fields present only on the REST payload (id/received_at/created_at wrapper)', () {
      final withExtra = {..._wireEvent(), 'id': 40, 'received_at': '2026-08-21T06:35:15.549Z'};

      final event = OrderEvent.fromWireJson(withExtra);

      expect(event, isNotNull);
      expect(event!.data.id, 'ord_1');
    });
  });

  group('QR table orders', () {
    Map<String, dynamic> qrEvent() {
      final e = _wireEvent();
      final data = e['data'] as Map<String, dynamic>;
      e['data'] = {
        ...data,
        'id': 'QR-ABCD2345',
        'source': 'qr_table',
        'payment_status': 'paid',
        'payment_provider': 'test',
        'notes': 'serve together',
        'items': [
          {
            'product_id': '10:20',
            'product_name': 'Americano · Iced',
            'quantity': 2,
            'price': 120,
            'notes': 'less ice',
          },
        ],
      };
      return e;
    }

    test('parses source, payment and notes', () {
      final data = OrderEvent.fromWireJson(qrEvent())!.data;

      expect(data.isQrOrder, isTrue);
      expect(data.isTestPayment, isTrue);
      expect(data.paymentStatus, 'paid');
      expect(data.notes, 'serve together');
      expect(data.items.single.notes, 'less ice');
    });

    test('survives the local storage round-trip', () {
      final data = OrderData.fromJson(OrderEvent.fromWireJson(qrEvent())!.data.toJson());

      expect(data.isQrOrder, isTrue);
      expect(data.paymentProvider, 'test');
      expect(data.notes, 'serve together');
      expect(data.items.single.notes, 'less ice');
    });

    test('keeps how a Maya-paid order was paid', () {
      final e = qrEvent();
      e['data'] = {
        ...e['data'] as Map<String, dynamic>,
        'payment_provider': 'maya',
        'payment_method': 'gcash',
        'payment_reference': 'RC-1001',
      };
      final parsed = OrderEvent.fromWireJson(e)!.data;
      final data = OrderData.fromJson(parsed.toJson());

      expect(data.isTestPayment, isFalse);
      expect(data.paymentMethod, 'gcash');
      expect(data.paymentReference, 'RC-1001');
    });

    test('a missing or blank payment reference stays null', () {
      expect(OrderEvent.fromWireJson(qrEvent())!.data.paymentReference, isNull);
      final e = qrEvent();
      e['data'] = {
        ...e['data'] as Map<String, dynamic>,
        'payment_reference': '  ',
      };
      expect(OrderEvent.fromWireJson(e)!.data.paymentReference, isNull);
    });

    test('Cartivo orders are not QR orders and blank notes stay null', () {
      final data = OrderEvent.fromWireJson(_wireEvent())!.data;

      expect(data.isQrOrder, isFalse);
      expect(data.notes, isNull);
      expect(data.items.single.notes, isNull);
    });
  });
}
