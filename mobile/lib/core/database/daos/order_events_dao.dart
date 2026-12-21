import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/order_events_table.dart';

part 'order_events_dao.g.dart';

@DriftAccessor(tables: [OrderEventsTable])
class OrderEventsDao extends DatabaseAccessor<AppDatabase> with _$OrderEventsDaoMixin {
  OrderEventsDao(super.db);

  /// Runs [action] inside a single database transaction. Drift buffers the
  /// table-update notifications raised by writes in [action] and dispatches
  /// them once, on commit — so a reactive query like [watchOrders] re-emits
  /// a single time for the whole batch instead of once per row.
  Future<void> runInTransaction(Future<void> Function() action) =>
      transaction(action);

  /// Upserts the latest known state for an order, keyed by [orderId].
  Future<void> upsertOrder({
    required String orderId,
    required String storeId,
    required String eventType,
    required String payload,
  }) {
    return into(orderEventsTable).insertOnConflictUpdate(
      OrderEventsTableCompanion.insert(
        orderId: orderId,
        storeId: storeId,
        eventType: eventType,
        payload: payload,
      ),
    );
  }

  /// Count of every persisted order for [storeId] — no status filtering, so
  /// it always equals the length of the [watchOrders] list (and the number of
  /// distinct orders the history endpoint returned). Cancelled/fulfilled
  /// orders are counted too; the badge is "orders on record", not "orders
  /// needing attention".
  Stream<int> watchOrderCount(String storeId) {
    final query = selectOnly(orderEventsTable)
      ..addColumns([orderEventsTable.orderId.count()])
      ..where(orderEventsTable.storeId.equals(storeId));
    return query.map((row) => row.read(orderEventsTable.orderId.count()) ?? 0).watchSingle();
  }

  /// All persisted orders for [storeId], by row update time; the repository
  /// re-sorts by order creation time for display. Backs
  /// the Orders screen list, so it matches [watchOrderCount] — both read
  /// the same on-disk state instead of relying on the in-memory live feed.
  Stream<List<OrderEventsTableData>> watchOrders(String storeId) {
    return (select(orderEventsTable)
          ..where((t) => t.storeId.equals(storeId))
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .watch();
  }

  /// Every persisted order for [storeId], once (not a stream) — what the
  /// X/Z readings list as online orders.
  Future<List<OrderEventsTableData>> ordersForStore(String storeId) =>
      (select(orderEventsTable)..where((t) => t.storeId.equals(storeId))).get();

  /// The ids of every persisted order for [storeId].
  Future<Set<String>> orderIdsForStore(String storeId) async {
    final rows = await (selectOnly(orderEventsTable)
          ..addColumns([orderEventsTable.orderId])
          ..where(orderEventsTable.storeId.equals(storeId)))
        .get();
    return rows.map((r) => r.read(orderEventsTable.orderId)!).toSet();
  }

  /// Deletes the persisted [orderIds] for [storeId] — orders the server no
  /// longer returns.
  Future<void> deleteOrders(String storeId, Set<String> orderIds) {
    return (delete(orderEventsTable)
          ..where((t) => t.storeId.equals(storeId) & t.orderId.isIn(orderIds)))
        .go();
  }

  /// Removes the persisted row for [orderId] under [storeId] — the local
  /// side of a live `order.deleted` event. A no-op when nothing matches.
  Future<void> deleteOrder(String storeId, String orderId) {
    return (delete(orderEventsTable)
          ..where((t) => t.orderId.equals(orderId) & t.storeId.equals(storeId)))
        .go();
  }
}
