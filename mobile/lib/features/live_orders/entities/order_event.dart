/// The subset of the webhook-receiver's `event_type` values this app
/// currently cares about. `payment.*` and `inventory.updated` are ignored —
/// see [OrderEventType.fromWire].
enum OrderEventType {
  created,
  updated,
  cancelled,
  deleted;

  static OrderEventType? fromWire(String eventType) {
    switch (eventType) {
      case 'order.created':
        return OrderEventType.created;
      case 'order.updated':
        return OrderEventType.updated;
      case 'order.cancelled':
        return OrderEventType.cancelled;
      case 'order.deleted':
        return OrderEventType.deleted;
      default:
        // Forward-compat: any unrecognized order.* type (e.g. order.fulfilled,
        // order.shipped) is treated as an update rather than silently dropped.
        if (eventType.startsWith('order.')) return OrderEventType.updated;
        return null;
    }
  }
}

class OrderEventItem {
  const OrderEventItem({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.price,
    this.notes,
  });

  final String productId;
  final String productName;
  final int quantity;
  final num price;

  /// Customer's request for this line (e.g. "less ice"); QR table orders.
  final String? notes;

  /// Lenient on purpose: a line item with an odd/missing field falls back to
  /// a sensible default rather than throwing, so one bad item can't drop the
  /// whole order off the screen. `quantity` also tolerates a JSON number that
  /// decodes as a double.
  factory OrderEventItem.fromJson(Map<String, dynamic> json) => OrderEventItem(
    productId: json['product_id']?.toString() ?? '',
    productName: json['product_name']?.toString() ?? '',
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    price: json['price'] as num? ?? 0,
    notes: _nonEmpty(json['notes']),
  );
}

String? _nonEmpty(Object? value) {
  final s = value?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

enum FulfillmentType {
  onSite,
  pickup,
  delivery,
  other;

  static FulfillmentType fromWire(String? value) {
    switch (value) {
      case 'on_site':
        return FulfillmentType.onSite;
      case 'pickup':
        return FulfillmentType.pickup;
      case 'delivery':
        return FulfillmentType.delivery;
      default:
        // Unrecognized values (e.g. the webhook-receiver's own sandbox has
        // been observed sending "TEST") fall back here instead of throwing,
        // so an unfamiliar value doesn't crash event parsing.
        return FulfillmentType.other;
    }
  }

  /// Inverse of [fromWire] — used only when re-serializing for local
  /// storage (see [OrderData.toJson]), so a persisted-then-reloaded order
  /// round-trips through the same values instead of drifting to [other].
  String get wireValue => switch (this) {
    FulfillmentType.onSite => 'on_site',
    FulfillmentType.pickup => 'pickup',
    FulfillmentType.delivery => 'delivery',
    FulfillmentType.other => 'other',
  };
}

/// `on_site` orders are required to carry [OrderData.facilityId]/
/// [facilityName]; `pickup`/`delivery` never do.
class OrderData {
  const OrderData({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.customerEmail,
    required this.status,
    required this.total,
    required this.currency,
    required this.districtId,
    required this.districtName,
    required this.fulfillmentType,
    required this.facilityId,
    required this.facilityName,
    required this.createdAt,
    required this.updatedAt,
    required this.items,
    required this.merchantId,
    this.pickupDate,
    this.pickupTime,
    this.pickupNotes,
    this.source,
    this.paymentStatus,
    this.paymentProvider,
    this.paymentMethod,
    this.paymentReference,
    this.notes,
  });

  final String id;
  final String customerId;
  final String? customerName;
  final String? customerEmail;
  final String status;
  final num total;
  final String currency;
  final String? districtId;
  final String? districtName;
  final FulfillmentType fulfillmentType;
  final String? facilityId;
  final String? facilityName;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<OrderEventItem> items;
  final String merchantId;

  /// Pickup schedule as sent by Cartivo (`2026-10-01` / `15:00`), only set on
  /// `pickup` orders. Kept as raw strings; the UI formats them for display.
  final String? pickupDate;
  final String? pickupTime;
  final String? pickupNotes;

  /// `qr_table` for orders placed by scanning a table QR code. Those live in
  /// the webhook-receiver, not Cartivo, so their status goes back through the
  /// receiver ([isQrOrder]).
  final String? source;

  /// QR orders only: `paid` once the customer paid; [paymentProvider] `test`
  /// means a simulated payment — collect the money at the counter.
  final String? paymentStatus;
  final String? paymentProvider;

  /// How a QR order was paid as Maya reports it (gcash, qrph, maya,
  /// card...); null when unknown.
  final String? paymentMethod;

  /// Maya's receipt / transaction reference for a paid QR order; null when
  /// Maya has not issued one (or the order is not a paid QR order).
  final String? paymentReference;

  /// Customer's note for the whole order (QR orders).
  final String? notes;

  bool get isQrOrder => source == 'qr_table';
  bool get isTestPayment => paymentProvider == 'test';

  /// Lenient on purpose: only [id] is truly required (it keys the local row
  /// and every update call). Every other field falls back to a sane default
  /// rather than throwing, so an order with an unexpected/missing field still
  /// reaches the Orders screen instead of being silently dropped.
  factory OrderData.fromJson(Map<String, dynamic> json) {
    final created = DateTime.tryParse(json['created_at']?.toString() ?? '');
    final updated = DateTime.tryParse(json['updated_at']?.toString() ?? '');
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    return OrderData(
      id: json['id'] as String,
      customerId: json['customer_id']?.toString() ?? '',
      customerName: json['customer_name'] as String?,
      customerEmail: json['customer_email'] as String?,
      status: json['status']?.toString() ?? 'unknown',
      total: json['total'] as num? ?? 0,
      currency: json['currency']?.toString() ?? '',
      districtId: json['district_id'] as String?,
      districtName: json['district_name'] as String?,
      fulfillmentType: FulfillmentType.fromWire(
        json['fulfillment_type'] as String?,
      ),
      facilityId: json['facility_id'] as String?,
      facilityName: json['facility_name'] as String?,
      createdAt: created ?? updated ?? epoch,
      updatedAt: updated ?? created ?? epoch,
      items:
          (json['items'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(OrderEventItem.fromJson)
              .toList(),
      merchantId: json['merchant_id']?.toString() ?? '',
      pickupDate: json['pickup_date']?.toString(),
      pickupTime: json['pickup_time']?.toString(),
      pickupNotes: json['pickup_notes']?.toString(),
      source: _nonEmpty(json['source']),
      paymentStatus: _nonEmpty(json['payment_status']),
      paymentProvider: _nonEmpty(json['payment_provider']),
      paymentMethod: _nonEmpty(json['payment_method']),
      paymentReference: _nonEmpty(json['payment_reference']),
      notes: _nonEmpty(json['notes']),
    );
  }

  /// Round-trips through [OrderEventsLocalRepository] storage — only the
  /// fields the Orders screen actually renders need to survive the trip.
  Map<String, dynamic> toJson() => {
    'id': id,
    'customer_id': customerId,
    'customer_name': customerName,
    'customer_email': customerEmail,
    'status': status,
    'total': total,
    'currency': currency,
    'district_id': districtId,
    'district_name': districtName,
    'fulfillment_type': fulfillmentType.wireValue,
    'facility_id': facilityId,
    'facility_name': facilityName,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'items':
        items
            .map(
              (i) => {
                'product_id': i.productId,
                'product_name': i.productName,
                'quantity': i.quantity,
                'price': i.price,
                'notes': i.notes,
              },
            )
            .toList(),
    'merchant_id': merchantId,
    'pickup_date': pickupDate,
    'pickup_time': pickupTime,
    'pickup_notes': pickupNotes,
    'source': source,
    'payment_status': paymentStatus,
    'payment_provider': paymentProvider,
    'payment_method': paymentMethod,
    'payment_reference': paymentReference,
    'notes': notes,
  };
}

class OrderEvent {
  const OrderEvent({
    required this.eventId,
    required this.type,
    required this.data,
  });

  final String eventId;
  final OrderEventType type;
  final OrderData data;

  /// Parses one event off either the live WS feed or the REST history
  /// endpoint — both send `{event_type, event_id, data, ...}`, the REST
  /// payload just wraps extra fields (`id`, `received_at`, `created_at`)
  /// around the same three. Returns `null` (never throws) for an
  /// unrecognized `event_type` or a malformed/missing `data`, so a single
  /// bad row never takes down a whole batch of events.
  static OrderEvent? fromWireJson(Map<String, dynamic> json) {
    try {
      final type = OrderEventType.fromWire(json['event_type'] as String);
      if (type == null) return null;
      final dataJson = _normalizeData(json);
      if (dataJson == null) return null;
      return OrderEvent(
        eventId: json['event_id'] as String,
        type: type,
        data: OrderData.fromJson(dataJson),
      );
    } catch (_) {
      return null;
    }
  }

  /// `order.deleted` tombstones carry no order snapshot — the receiver has
  /// been observed sending `data` as a full object, a bare order-id string,
  /// or omitting it in favor of a top-level `order_id`. Normalize all three
  /// to the map [OrderData.fromJson] expects, instead of letting the bare
  /// cast in the try above throw and silently drop the deletion.
  static Map<String, dynamic>? _normalizeData(Map<String, dynamic> json) {
    final data = json['data'];
    if (data is Map<String, dynamic>) return data;
    if (data is String && data.isNotEmpty) return {'id': data};
    final orderId = json['order_id'];
    if (orderId is String && orderId.isNotEmpty) return {'id': orderId};
    return null;
  }
}

extension OrderEventAttention on OrderEvent {
  /// Pending or preparing: the orders staff still have to act on.
  bool get needsAttention {
    if (type == OrderEventType.cancelled) return false;
    final s = data.status.toLowerCase();
    return s == 'pending' || s == 'preparing';
  }
}
