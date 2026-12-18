import 'discount.dart';
import 'line_item.dart';
import 'sale.dart';

/// An order the cashier parked ("saved ticket") so they can serve someone
/// else and come back to it later.
class HeldTicket {
  const HeldTicket({
    required this.id,
    required this.name,
    required this.savedAt,
    required this.type,
    required this.items,
  });

  final String id;

  /// What the cashier typed to recognise it ("Table 4"); may be empty.
  final String name;
  final DateTime savedAt;
  final String type;
  final List<LineItem> items;

  int get totalQuantity => items.fold(0, (s, i) => s + i.quantity);

  double get total =>
      items.fold(0.0, (s, i) => s + i.lineSubtotal) -
      items.fold(0.0, (s, i) => s + i.discountAmount);

  /// The ticket as an open cart again.
  Sale toSale() => Sale(type: type, items: items, createdAt: DateTime.now());

  factory HeldTicket.fromSale(Sale sale, {required String id, String name = ''}) =>
      HeldTicket(
        id: id,
        name: name.trim(),
        savedAt: DateTime.now(),
        type: sale.type,
        items: sale.items,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'savedAt': savedAt.toIso8601String(),
        'type': type,
        'items': [for (final i in items) lineItemToJson(i)],
      };

  factory HeldTicket.fromJson(Map<String, Object?> json) => HeldTicket(
        id: json['id']! as String,
        name: (json['name'] as String?) ?? '',
        savedAt: DateTime.parse(json['savedAt']! as String),
        type: (json['type'] as String?) ?? 'dine_in',
        items: [
          for (final i in (json['items']! as List<Object?>))
            lineItemFromJson((i! as Map).cast<String, Object?>()),
        ],
      );
}

Map<String, Object?> lineItemToJson(LineItem item) => {
      'id': item.id,
      'productId': item.productId,
      'productName': item.productName,
      'groupName': item.groupName,
      'imageUrl': item.imageUrl,
      'basePrice': item.basePrice,
      'quantity': item.quantity,
      'notes': item.notes,
      'variantName': item.variantName,
      'discount': _discountToJson(item.discount),
      'modifiers': [
        for (final g in item.modifiers)
          {
            'groupId': g.groupId,
            'groupName': g.groupName,
            'selected': [
              for (final o in g.selected)
                {
                  'optionId': o.optionId,
                  'name': o.name,
                  'additionalPrice': o.additionalPrice,
                },
            ],
          },
      ],
    };

LineItem lineItemFromJson(Map<String, Object?> json) => LineItem(
      id: json['id']! as String,
      productId: json['productId']! as int,
      productName: json['productName']! as String,
      groupName: (json['groupName'] as String?) ?? '',
      imageUrl: json['imageUrl'] as String?,
      basePrice: (json['basePrice']! as num).toDouble(),
      quantity: json['quantity']! as int,
      notes: json['notes'] as String?,
      variantName: (json['variantName'] as String?) ?? '',
      discount: _discountFromJson(json['discount'] as Map<Object?, Object?>?),
      modifiers: [
        for (final rawGroup in (json['modifiers'] as List<Object?>? ?? const []))
          _modifierGroupFromJson((rawGroup! as Map).cast<String, Object?>()),
      ],
    );

SelectedModifierGroup _modifierGroupFromJson(Map<String, Object?> json) =>
    SelectedModifierGroup(
      groupId: json['groupId']! as int,
      groupName: json['groupName']! as String,
      selected: [
        for (final rawOpt in (json['selected']! as List<Object?>))
          _modifierOptionFromJson((rawOpt! as Map).cast<String, Object?>()),
      ],
    );

SelectedModifierOption _modifierOptionFromJson(Map<String, Object?> json) =>
    SelectedModifierOption(
      optionId: json['optionId']! as int,
      name: json['name']! as String,
      additionalPrice: (json['additionalPrice']! as num).toDouble(),
    );

Map<String, Object?>? _discountToJson(Discount? discount) => switch (discount) {
      null => null,
      SeniorPwdDiscount d => {
          'kind': 'senior_pwd',
          'beneficiaryId': d.beneficiaryId,
          'beneficiaryName': d.beneficiaryName,
        },
      PromoDiscount d => {'kind': 'promo', 'code': d.code},
    };

Discount? _discountFromJson(Map<Object?, Object?>? json) {
  if (json == null) return null;
  return switch (json['kind']) {
    'senior_pwd' => SeniorPwdDiscount(
        beneficiaryId: json['beneficiaryId']! as String,
        beneficiaryName: json['beneficiaryName']! as String,
      ),
    'promo' => PromoDiscount(code: json['code']! as String),
    _ => null,
  };
}
