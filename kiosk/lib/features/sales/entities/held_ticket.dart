import 'package:decimal/decimal.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';

import '../enums/sale_type.dart';
import 'discount.dart';
import 'line_item.dart';
import 'sale.dart';
import 'selected_modifier.dart';
import 'selected_option.dart';
import 'selected_variant.dart';

/// A cart the cashier parked ("saved ticket") to serve another customer first.
///
/// Held tickets live only on this device (see `HeldTicketsNotifier`); nothing is sent to
/// the backend until the ticket is resumed and checked out like a normal sale.
class HeldTicket {
  const HeldTicket({
    required this.id,
    required this.label,
    required this.savedAt,
    required this.savedBy,
    required this.sale,
  });

  final String id;

  /// Free-text name for the ticket (table, customer, ...). May be empty.
  final String label;
  final DateTime savedAt;

  /// Full name of the cashier who parked it.
  final String savedBy;
  final Sale sale;

  int get itemCount => sale.items.fold(0, (sum, item) => sum + item.quantity);

  Decimal get totalAmount => sale.totalAmount;

  /// What to show in lists: the label, or a time-based fallback.
  String displayName(String Function(DateTime) formatTime) =>
      label.trim().isNotEmpty ? label.trim() : 'Ticket ${formatTime(savedAt)}';

  // ── JSON ─────────────────────────────────────────────────────────────────────
  //
  // Hand-written on purpose: dart_mappable cannot reliably decode the polymorphic
  // `Discount` hierarchy in this project's setup, and a parked cart must never fail to
  // load. Money is stored as strings to keep Decimal exact.

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'savedAt': savedAt.toIso8601String(),
    'savedBy': savedBy,
    'sale': {
      'id': sale.id,
      'type': sale.type.name,
      'createdAt': sale.createdAt.toIso8601String(),
      'items': sale.items.map(_lineItemToJson).toList(),
    },
  };

  factory HeldTicket.fromJson(Map<String, dynamic> json) {
    final saleJson = json['sale'] as Map<String, dynamic>;
    return HeldTicket(
      id: json['id'] as String,
      label: json['label'] as String? ?? '',
      savedAt: DateTime.parse(json['savedAt'] as String),
      savedBy: json['savedBy'] as String? ?? '',
      sale: Sale(
        id: saleJson['id'] as String,
        type: _saleTypeFromName(saleJson['type'] as String) ?? SaleType.dineIn,
        createdAt: DateTime.parse(saleJson['createdAt'] as String),
        items:
            (saleJson['items'] as List)
                .map((it) => _lineItemFromJson(it as Map<String, dynamic>))
                .toIList(),
      ),
    );
  }
}

SaleType? _saleTypeFromName(String? name) {
  if (name == null) return null;
  for (final type in SaleType.values) {
    if (type.name == name) return type;
  }
  return null;
}

Map<String, dynamic> _lineItemToJson(LineItem item) => {
  'id': item.id,
  'productId': item.productId,
  'productName': item.productName,
  'categoryName': item.categoryName,
  'productImage': item.productImage,
  'quantity': item.quantity,
  'variant': {
    'id': item.variant.id,
    'name': item.variant.name,
    'price': item.variant.price.toString(),
  },
  'modifiers':
      item.modifiers
          .map(
            (modifier) => {
              'id': modifier.id,
              'name': modifier.name,
              'options':
                  modifier.options
                      .map(
                        (option) => {
                          'id': option.id,
                          'name': option.name,
                          'price': option.price.toString(),
                        },
                      )
                      .toList(),
            },
          )
          .toList(),
  'discount': item.discount == null ? null : _discountToJson(item.discount!),
  'itemSaleType': item.itemSaleType?.name,
  'notes': item.notes,
};

LineItem _lineItemFromJson(Map<String, dynamic> json) {
  final variant = json['variant'] as Map<String, dynamic>;
  final discount = json['discount'] as Map<String, dynamic>?;
  return LineItem(
    id: json['id'] as String,
    productId: json['productId'] as int,
    productName: json['productName'] as String,
    categoryName: json['categoryName'] as String? ?? '',
    productImage: json['productImage'] as String? ?? '',
    quantity: json['quantity'] as int,
    variant: SelectedVariant(
      id: variant['id'] as int,
      name: variant['name'] as String,
      price: Decimal.parse(variant['price'] as String),
    ),
    modifiers:
        (json['modifiers'] as List).map((raw) {
          final modifier = raw as Map<String, dynamic>;
          return SelectedModifier(
            id: modifier['id'] as int,
            name: modifier['name'] as String,
            options:
                (modifier['options'] as List).map((rawOption) {
                  final option = rawOption as Map<String, dynamic>;
                  return SelectedOption(
                    id: option['id'] as int,
                    name: option['name'] as String,
                    price: Decimal.parse(option['price'] as String),
                  );
                }).toIList(),
          );
        }).toIList(),
    discount: discount == null ? null : _discountFromJson(discount),
    itemSaleType: _saleTypeFromName(json['itemSaleType'] as String?),
    notes: json['notes'] as String?,
  );
}

Map<String, dynamic> _discountToJson(Discount discount) {
  return switch (discount) {
    SeniorPwdDiscount(:final beneficiaryId, :final beneficiaryName) => {
      'type': 'seniorPwd',
      'beneficiaryId': beneficiaryId,
      'beneficiaryName': beneficiaryName,
    },
    PercentageDiscount(:final code, :final rate) => {
      'type': 'percentage',
      'code': code,
      'rate': rate.toString(),
    },
    FixedAmountDiscount(:final code, :final amount) => {
      'type': 'fixed',
      'code': code,
      'amount': amount.toString(),
    },
  };
}

Discount _discountFromJson(Map<String, dynamic> json) {
  return switch (json['type']) {
    'seniorPwd' => SeniorPwdDiscount(
      beneficiaryId: json['beneficiaryId'] as String,
      beneficiaryName: json['beneficiaryName'] as String,
    ),
    'percentage' => PercentageDiscount(
      code: json['code'] as String,
      rate: Decimal.parse(json['rate'] as String),
    ),
    'fixed' => FixedAmountDiscount(
      code: json['code'] as String,
      amount: Decimal.parse(json['amount'] as String),
    ),
    final other => throw FormatException('Unknown discount type: $other'),
  };
}
