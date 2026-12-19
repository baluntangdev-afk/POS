import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../config/feature_flags.dart';
import '../../../core/connectivity/connectivity_status_provider.dart';
import '../../../core/result/result.dart';
import '../../../core/services/notifications/order_notifications_service.dart';
import '../../../data/backend_api/sources/orders_history_api.dart';
import '../../auth/state/auth_providers.dart';
import '../../auth/state/auth_state.dart';
import '../../settings/state/store_info_notifier.dart';
import '../entities/merchant_device_state.dart';
import '../entities/order_event.dart';
import '../entities/orders_feed_state.dart';
import '../entities/pos_order_status.dart';
import '../repositories/cartivo_pos_repository.dart';
import '../repositories/device_token_repository.dart';
import '../repositories/order_events_local_repository.dart';
import '../repositories/orders_live_feed_repository.dart';
import '../repositories/webhook_auth_repository.dart';
import '../use_cases/cartivo_pos_error.dart';
import '../use_cases/device_registration_status.dart';
import '../use_cases/device_token_error.dart';
import '../use_cases/latest_event_per_order.dart';
import '../use_cases/order_update_error.dart';
import '../use_cases/webhook_auth_error.dart';
import 'device_token_status_provider.dart';
import 'merchant_device_notifier.dart';
import 'webhook_auth_status_provider.dart';

const _initialBackoff = Duration(seconds: 1);
const _maxBackoff = Duration(seconds: 30);
const _stableConnectionThreshold = Duration(seconds: 5);
const _readyTimeout = Duration(seconds: 10);

final ordersFeedNotifierProvider =
    AsyncNotifierProvider<OrdersFeedNotifier, OrdersFeedState>(
      OrdersFeedNotifier.new,
      name: 'ordersFeedNotifierProvider',
    );

class OrdersFeedNotifier extends AsyncNotifier<OrdersFeedState> {
  StreamSubscription<OrderEvent>? _subscription;
  OrdersSocketSession? _session;
  Timer? _retryTimer;
  Duration _backoff = _initialBackoff;
  DateTime? _connectedAt;
  String? _storeId;
  final Queue<String> _recentEventIds = Queue();
  final Set<String> _seenEventIds = {};

  @override
  Future<OrdersFeedState> build() async {
    ref.keepAlive();
    // Rebuilds (tearing down the old socket via onDispose) when the orders
    // server address is changed from the login screen's server settings.
    ref.watch(ordersLiveFeedRepositoryProvider);
    final authed = ref.watch(authNotifierProvider) is AuthAuthenticated;
    // A failed store-info provisioning (e.g. an unrecognized merchant/store ID)
    // leaves storeInfoProvider in an error state whose retained value is still
    // the previous store. Treat that as "no store" so the feed tears down and
    // the Dashboard pill reads "off", instead of reconnecting for — or showing
    // a stale "connected" against — a store the orders service rejected.
    String storeId;
    try {
      final storeInfo = await ref.watch(storeInfoProvider.future);
      storeId = storeInfo?.storeId ?? '';
    } catch (_) {
      storeId = '';
    }
    // Re-runs whenever the device's registration status changes (a cached
    // status rehydrated on launch, or a fresh one from a startup / manual
    // `/devices/register` re-check) — the feed connects only once the
    // device is a confirmed `approved` enrolment. A failed local read (e.g.
    // secure storage) is treated as "not approved" rather than throwing —
    // this is a local-only read, so a failure here shouldn't blow up the
    // whole feed provider.
    MerchantDeviceState deviceState;
    try {
      deviceState = await ref.watch(merchantDeviceNotifierProvider.future);
    } catch (_) {
      deviceState = const MerchantDeviceState();
    }
    ref.onDispose(_teardown);
    ref.listen(isOnlineProvider, _onConnectivityChange);

    if (!authed || storeId.isEmpty || !_isApproved(deviceState)) {
      _teardown();
      return const OrdersFeedState(
        connection: OrdersFeedConnection.disconnected,
      );
    }

    unawaited(_connect(storeId));
    return const OrdersFeedState(connection: OrdersFeedConnection.connecting);
  }

  Future<void> checkConnection() async {
    final authed = ref.read(authNotifierProvider) is AuthAuthenticated;
    String storeId;
    try {
      final storeInfo = await ref.read(storeInfoProvider.future);
      storeId = storeInfo?.storeId ?? '';
    } catch (_) {
      storeId = '';
    }
    MerchantDeviceState deviceState;
    try {
      deviceState = await ref.read(merchantDeviceNotifierProvider.future);
    } catch (_) {
      deviceState = const MerchantDeviceState();
    }

    if (!authed || storeId.isEmpty || !_isApproved(deviceState)) {
      _teardown();
      state = const AsyncData(
        OrdersFeedState(connection: OrdersFeedConnection.disconnected),
      );
      return;
    }

    final current = state.value;
    final alreadyOnTarget =
        current != null &&
        current.storeId == storeId &&
        (current.connection == OrdersFeedConnection.connected ||
            current.connection == OrdersFeedConnection.connecting);
    if (alreadyOnTarget) return;

    // Either nothing's connected yet, or the store ID changed underneath an
    // existing session — tear down any stale socket for the old ID first.
    _teardown();
    state = AsyncData(
      (current ??
              const OrdersFeedState(
                connection: OrdersFeedConnection.connecting,
              ))
          .copyWith(
            connection: OrdersFeedConnection.connecting,
            storeId: storeId,
          ),
    );
    unawaited(_connect(storeId));
  }

  /// Reconnects immediately when the device comes back online while the
  /// socket is mid-backoff, instead of waiting out whatever delay
  /// [_scheduleReconnect] left in flight.
  void _onConnectivityChange(
    AsyncValue<bool>? previous,
    AsyncValue<bool> next,
  ) {
    final wasOnline = previous?.value ?? false;
    final isOnline = next.value ?? false;
    if (wasOnline || !isOnline) return;

    final connection = state.value?.connection;
    if (connection != OrdersFeedConnection.reconnecting &&
        connection != OrdersFeedConnection.disconnected) {
      return;
    }
    final storeId = _storeId ?? state.value?.storeId;
    if (storeId == null || storeId.isEmpty) return;
    unawaited(_connect(storeId));
  }

  Future<void> _connect(String storeId) async {
    _retryTimer?.cancel();
    try {
      _storeId = storeId;
      await _ensureToken(storeId);
      final deviceToken =
          kSkipDeviceRegistration ? null : await _ensureDeviceToken(storeId);
      await _syncHistory(storeId, announceNew: true);
      final repository = ref.read(ordersLiveFeedRepositoryProvider);
      final session = repository.connect(storeId, bearerToken: deviceToken);
      _session = session;
      await session.ready.timeout(_readyTimeout);

      _connectedAt = DateTime.now();
      _subscription = session.events.listen(
        _onEvent,
        onError: _onDrop,
        onDone: _onDrop,
      );
      _setConnection(OrdersFeedConnection.connected, storeId: storeId);
    } catch (error, stackTrace) {
      final reason = switch (error) {
        WebhookAuthException(:final message) => message,
        DeviceTokenException(:final message) => message,
        _ => error.toString(),
      };
      debugPrint('[OrdersFeed] connect failed: $reason\n$stackTrace');
      unawaited(_session?.close());
      _session = null;
      // A handshake the receiver rejected as unauthorized (401/403) means the
      // cached device token is stale/revoked — drop it so the next attempt
      // re-mints instead of replaying the same dead token.
      if (error is! DeviceTokenException && _looksLikeAuthRejection(error)) {
        unawaited(ref.read(deviceTokenRepositoryProvider).invalidate());
      }
      _setConnection(OrdersFeedConnection.reconnecting);
      _scheduleReconnect(storeId);
    }
  }

  /// Mints the orders-service token, reporting a rejected request to
  /// [webhookAuthStatusProvider] (which drives the toast) before letting the
  /// failure fall through to [_connect]'s reconnect handling.
  Future<void> _ensureToken(String storeId) async {
    final status = ref.read(webhookAuthStatusProvider.notifier);
    try {
      await ref.read(webhookAuthRepositoryProvider).ensureToken(storeId);
      status.clear();
    } on WebhookAuthException catch (error) {
      status.reportFailure(error.reason, error.message);
      rethrow;
    }
  }

  /// Mints (or reuses) the `/devices/token` bearer for [storeId] that
  /// authenticates the WS handshake, reporting a rejection to
  /// [deviceTokenStatusProvider] (which drives the toast) before letting the
  /// failure fall through to [_connect]'s reconnect handling.
  Future<String> _ensureDeviceToken(String storeId) async {
    final status = ref.read(deviceTokenStatusProvider.notifier);
    try {
      final token = await ref
          .read(deviceTokenRepositoryProvider)
          .ensureToken(storeId);
      status.clear();
      return token;
    } on DeviceTokenException catch (error) {
      status.reportFailure(error.reason, error.message);
      rethrow;
    }
  }

  /// Whether a failed handshake looks like the receiver rejecting the bearer
  /// (`IOWebSocketChannel` surfaces the HTTP status in the exception text).
  bool _looksLikeAuthRejection(Object error) {
    final text = error.toString();
    return text.contains('401') ||
        text.contains('403') ||
        text.toLowerCase().contains('unauthorized') ||
        text.toLowerCase().contains('forbidden');
  }

  /// Backfills local order history for [storeId] from the REST endpoint by
  /// merging it into the local table: every returned order is upserted, and
  /// only orders that were already stored but the server no longer returns are
  /// deleted. Runs before the socket opens in [_connect] (covering login
  /// and store-ID changes for free, since both already rebuild this
  /// notifier); also callable standalone via [refreshHistory]. Best-effort:
  /// a failure here doesn't stop the socket from connecting, and doesn't
  /// surface an error to the UI — the screen keeps showing whatever's
  /// already persisted.
  ///
  /// The writes run in one DB transaction so the Orders screen's reactive
  /// query re-emits a single time, on commit. The stored ids are read before
  /// the fetch, so a live socket event saved while the fetch is in flight is
  /// never in the delete set.
  ///
  /// With [announceNew], orders that are new to this device and still need
  /// staff raise one summary notification: they arrived while the feed was
  /// down, so no live event announced them. The first sync after install has
  /// nothing stored to compare against and stays silent.
  Future<void> _syncHistory(String storeId, {bool announceNew = false}) async {
    try {
      final repository = ref.read(orderEventsLocalRepositoryProvider);
      final known = await repository.orderIdsForStore(storeId);
      final events = await ref
          .read(ordersHistoryApiProvider)
          .fetchEvents(storeId);
      // The history endpoint returns the full per-event log; collapse it to
      // the latest event per order before persisting.
      final orders = latestEventPerOrder(events);
      final returned = {for (final o in orders) o.data.id};
      await repository.runInTransaction(() async {
        for (final event in orders) {
          await repository.save(event, storeId: storeId);
        }
        final gone = known.difference(returned);
        if (gone.isNotEmpty) await repository.deleteOrders(storeId, gone);
      });
      if (announceNew && known.isNotEmpty) {
        final fresh = orders.where(
          (o) => !known.contains(o.data.id) && o.needsAttention,
        );
        if (fresh.isNotEmpty) {
          unawaited(
            ref
                .read(orderNotificationsServiceProvider)
                .notifyNewOrders(fresh.length),
          );
        }
      }
    } catch (e, st) {
      debugPrint('[OrdersFeed] history backfill failed: $e\n$st');
    }
  }

  /// Re-fetches order history from the REST endpoint and merges it into
  /// local storage, without touching the live socket connection. Used by
  /// the Orders screen's on-mount load and pull-to-refresh. No-ops if this
  /// notifier hasn't resolved a store ID yet (not logged in / still
  /// connecting for the first time).
  Future<void> refreshHistory() async {
    final storeId = _storeId;
    if (storeId == null) return;
    await _syncHistory(storeId);
  }

  /// Manually updates an order through the REST endpoint and persists the
  /// returned `order.updated` event locally, so the Orders screen (which
  /// reads the persisted `order_events` table) reflects the change right
  /// away instead of waiting on the WS echo. The live feed will also
  /// broadcast the same event — [_onEvent]'s `_seenEventIds` guard de-dupes
  /// it. Returns the reason on failure so the caller can surface it.
  Future<Result<OrderEvent, OrderUpdateError>> applyOrderUpdate(
    String orderId, {
    required Map<String, dynamic> updates,
  }) async {
    final storeId = _storeId ?? state.value?.storeId;
    if (storeId == null || storeId.isEmpty) {
      return const Failure(OrderUpdateError.unknown);
    }
    try {
      final event = await ref
          .read(ordersHistoryApiProvider)
          .updateOrder(orderId, updates: updates);
      // Pre-seed the de-dupe set so the WS echo of this same event is
      // ignored by [_onEvent]; track it in _recentEventIds too so it's
      // still subject to the normal ring-buffer eviction.
      if (_seenEventIds.add(event.eventId)) {
        _recentEventIds.add(event.eventId);
        if (_recentEventIds.length > 200) {
          _seenEventIds.remove(_recentEventIds.removeFirst());
        }
      }
      await ref
          .read(orderEventsLocalRepositoryProvider)
          .save(event, storeId: storeId);
      return Success(event);
    } catch (e, st) {
      debugPrint('[OrdersFeed] applyOrderUpdate failed: $e\n$st');
      return Failure(orderUpdateErrorFrom(e));
    }
  }

  /// QR table orders aren't Cartivo orders: their status goes to the
  /// webhook-receiver, which also shows it to the customer.
  Future<Result<OrderEvent, OrderUpdateError>> updateQrOrderStatus(
    OrderEvent order,
    PosOrderStatus status, {
    String? reason,
  }) => applyOrderUpdate(
    order.data.id,
    updates: {
      'status': status.name,
      if (reason != null && reason.isNotEmpty) 'cancel_reason': reason,
    },
  );

  /// Pushes [status] for [order] to Cartivo (`POST /pos/orders/{n}/status`)
  /// and, once accepted, persists the order locally with the new status so the
  /// Orders screen reflects it right away. Returns the reason on failure so the
  /// caller can surface it.
  Future<Result<OrderEvent, CartivoPosFailure>> updateCartivoOrderStatus(
    OrderEvent order,
    PosOrderStatus status, {
    String? reason,
  }) async {
    final storeId = _storeId ?? state.value?.storeId;
    try {
      await ref
          .read(cartivoPosRepositoryProvider)
          .updateOrderStatus(order.data.id, status, reason: reason);
    } catch (e, st) {
      debugPrint('[OrdersFeed] updateCartivoOrderStatus failed: $e\n$st');
      return Failure(cartivoPosFailureFrom(e));
    }

    final json =
        order.data.toJson()
          ..['status'] = status.name
          ..['updated_at'] = DateTime.now().toUtc().toIso8601String();
    final updated = OrderEvent(
      eventId: order.eventId,
      type:
          status == PosOrderStatus.cancelled
              ? OrderEventType.cancelled
              : OrderEventType.updated,
      data: OrderData.fromJson(json),
    );
    // Cartivo already accepted the change; a local persistence hiccup
    // shouldn't be reported as a failed update — the next history sync
    // reconciles the row.
    if (storeId != null && storeId.isNotEmpty) {
      await ref
          .read(orderEventsLocalRepositoryProvider)
          .save(updated, storeId: storeId);
    }
    return Success(updated);
  }

  void _onEvent(OrderEvent event) {
    if (!_seenEventIds.add(event.eventId)) return;
    _recentEventIds.add(event.eventId);
    if (_recentEventIds.length > 200) {
      _seenEventIds.remove(_recentEventIds.removeFirst());
    }

    // Persist every event type, not just `created` — `updated`/`cancelled`
    // must overwrite the stored order state so the pending-orders badge
    // (driven by "latest event isn't a cancellation") stays accurate.
    // `deleted` is the exception: the order is removed locally rather than
    // upserted, since its tombstone carries no real status/total/items.
    final storeId = _storeId;
    if (storeId != null) {
      final repository = ref.read(orderEventsLocalRepositoryProvider);
      unawaited(
        event.type == OrderEventType.deleted
            ? repository.deleteOrder(storeId, event.data.id)
            : repository.save(event, storeId: storeId),
      );
    }

    final current =
        state.value ??
        const OrdersFeedState(connection: OrdersFeedConnection.connected);
    final events = [event, ...current.events];
    state = AsyncData(
      current.copyWith(
        connection: OrdersFeedConnection.connected,
        events: events.take(ordersFeedMaxEvents).toList(),
      ),
    );
  }

  void _onDrop([Object? error, StackTrace? stackTrace]) {
    if (_subscription == null) return; // already handled by a prior call
    unawaited(_subscription?.cancel());
    _subscription = null;
    unawaited(_session?.close());
    _session = null;

    final wasStable =
        _connectedAt != null &&
        DateTime.now().difference(_connectedAt!) > _stableConnectionThreshold;
    if (wasStable) _backoff = _initialBackoff;

    _setConnection(OrdersFeedConnection.reconnecting);
    final storeId = _storeId;
    if (storeId != null) _scheduleReconnect(storeId);
  }

  void _scheduleReconnect(String storeId) {
    _retryTimer?.cancel();
    _retryTimer = Timer(_backoff, () => unawaited(_connect(storeId)));
    final doubled = _backoff * 2;
    _backoff = doubled > _maxBackoff ? _maxBackoff : doubled;
  }

  void _setConnection(OrdersFeedConnection connection, {String? storeId}) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        connection: connection,
        storeId: storeId ?? current.storeId,
      ),
    );
  }

  /// Whether this device is a registered, backend-approved enrolment — the
  /// gate the live-orders socket connects behind. `status` falls back to the
  /// last value persisted on a previous launch when no live registration
  /// call has completed yet this session.
  bool _isApproved(MerchantDeviceState deviceState) =>
      kSkipDeviceRegistration ||
      deviceState.isRegistered &&
          deviceRegistrationStatusFrom(deviceState.status) ==
              DeviceRegistrationStatus.approved;

  void _teardown() {
    _retryTimer?.cancel();
    _retryTimer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    unawaited(_session?.close());
    _session = null;
    _backoff = _initialBackoff;
    _connectedAt = null;
    _storeId = null;
  }
}
