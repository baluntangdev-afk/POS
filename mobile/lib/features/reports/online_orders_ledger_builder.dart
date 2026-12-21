import 'dart:convert';

import '../../core/database/app_database.dart';
import '../live_orders/entities/order_event.dart';
import 'entities/report_data.dart';

/// The paid online orders (QR table orders and Cartivo orders) created in
/// `[from, to]`, for the "Online orders" section of the X/Z readings.
///
/// An order counts when it was actually paid online and is still standing:
///  - a QR order must have `payment_status == paid` through a real provider (a
///    `test` payment means the money is collected at the counter, where the
///    cashier rings it up as a normal sale);
///  - a Cartivo order is only ever sent to the POS once paid;
///  - a cancelled order never counts.
OnlineOrdersLedger buildOnlineOrdersLedger(
  Iterable<OrderEvent> orders, {
  required DateTime from,
  required DateTime to,
}) {
  final entries = <OnlineOrderEntry>[];
  for (final event in orders) {
    final o = event.data;
    if (event.type == OrderEventType.cancelled || o.status.toLowerCase() == 'cancelled') continue;
    if (o.isQrOrder && (o.paymentStatus != 'paid' || o.isTestPayment)) continue;
    if (o.createdAt.isBefore(from) || o.createdAt.isAfter(to)) continue;
    entries.add(OnlineOrderEntry(
      time: o.createdAt,
      orderId: o.id,
      source: o.isQrOrder ? 'qr_table' : 'cartivo',
      method: o.paymentMethod,
      reference: o.paymentReference,
      amount: o.total.toDouble(),
    ));
  }
  entries.sort((a, b) => a.time.compareTo(b.time));
  return OnlineOrdersLedger(entries);
}

/// Reads the store's persisted order feed and builds the ledger for a
/// reading's period. An order row that no longer parses is skipped.
Future<OnlineOrdersLedger> loadOnlineOrdersLedger(
  AppDatabase db, {
  required String? storeId,
  required DateTime from,
  required DateTime to,
}) async {
  if (storeId == null || storeId.isEmpty) return const OnlineOrdersLedger.empty();
  final rows = await db.orderEventsDao.ordersForStore(storeId);
  final events = <OrderEvent>[];
  for (final row in rows) {
    try {
      events.add(OrderEvent(
        eventId: row.orderId,
        type: OrderEventType.values.byName(row.eventType),
        data: OrderData.fromJson(jsonDecode(row.payload) as Map<String, dynamic>),
      ));
    } catch (_) {
      continue;
    }
  }
  return buildOnlineOrdersLedger(events, from: from, to: to);
}
