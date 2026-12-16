import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:pos_app/features/sales/entities/discount.dart';
import 'package:pos_app/features/sales/entities/held_ticket.dart';
import 'package:pos_app/features/sales/entities/line_item.dart';
import 'package:pos_app/features/sales/entities/sale.dart';
import 'package:pos_app/features/sales/entities/selected_modifier.dart';
import 'package:pos_app/features/sales/entities/selected_option.dart';
import 'package:pos_app/features/sales/entities/selected_variant.dart';
import 'package:pos_app/features/sales/enums/sale_type.dart';
import 'package:pos_app/features/sales/state/held_tickets_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Decimal d(String v) => Decimal.parse(v);

LineItem lineItem(String id, {Discount? discount, SaleType? type, String? notes}) => LineItem(
  id: id,
  productId: 7,
  productName: 'Iced Latte',
  categoryName: 'Coffee',
  productImage: '',
  quantity: 2,
  variant: SelectedVariant(id: 3, name: 'Large', price: d('120.50')),
  modifiers: IList([
    SelectedModifier(
      id: 1,
      name: 'Add-ons',
      options: IList([SelectedOption(id: 9, name: 'Extra shot', price: d('25'))]),
    ),
  ]),
  discount: discount,
  itemSaleType: type,
  notes: notes,
);

Sale sale(List<LineItem> items) => Sale(
  id: 'sale-1',
  type: SaleType.takeOut,
  items: items.toIList(),
  createdAt: DateTime.utc(2026, 12, 16, 9, 30),
);

void main() {
  group('HeldTicket JSON', () {
    test('round-trips items, modifiers, every discount type and notes', () {
      final original = HeldTicket(
        id: 't1',
        label: 'Table 5',
        savedAt: DateTime.utc(2026, 12, 16, 10),
        savedBy: 'Maria Cruz',
        sale: sale([
          lineItem('a', notes: 'no ice', type: SaleType.dineIn),
          lineItem(
            'b',
            discount: const SeniorPwdDiscount(beneficiaryId: 'SC-1', beneficiaryName: 'Lola'),
          ),
          lineItem('c', discount: PercentageDiscount(code: 'PROMO10', rate: d('10'))),
          lineItem('d', discount: FixedAmountDiscount(code: 'OFF50', amount: d('50'))),
        ]),
      );

      // Through real JSON text, like the on-disk storage does.
      final restored = HeldTicket.fromJson(
        jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>,
      );

      expect(restored.id, 't1');
      expect(restored.label, 'Table 5');
      expect(restored.savedBy, 'Maria Cruz');
      expect(restored.sale.type, SaleType.takeOut);
      expect(restored.sale.items.length, 4);
      expect(restored.sale.items[0].notes, 'no ice');
      expect(restored.sale.items[0].itemSaleType, SaleType.dineIn);
      expect(restored.sale.items[0].modifiers.first.options.first.name, 'Extra shot');
      expect(restored.sale.items[1].discount, isA<SeniorPwdDiscount>());
      expect(restored.sale.items[2].discount, isA<PercentageDiscount>());
      expect(restored.sale.items[3].discount, isA<FixedAmountDiscount>());
      // Money must be identical, not just similar.
      expect(restored.totalAmount, original.totalAmount);
      expect(restored.itemCount, 8);
    });
  });

  group('HeldTicketsNotifier', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    });

    ProviderContainer newContainer() {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return container;
    }

    test('holds tickets, keeps them across a restart, and removes them', () async {
      var container = newContainer();
      expect(await container.read(heldTicketsProvider.future), isEmpty);

      final notifier = container.read(heldTicketsProvider.notifier);
      final first = await notifier.hold(
        sale: sale([lineItem('a')]),
        savedBy: 'Maria',
        label: '  Table 1  ',
      );
      await notifier.hold(sale: sale([lineItem('b')]), savedBy: 'Maria');

      expect(first.label, 'Table 1');
      expect(container.read(heldTicketsProvider).requireValue.length, 2);

      // Simulate an app restart: new container, same storage.
      container = newContainer();
      final reloaded = await container.read(heldTicketsProvider.future);
      expect(reloaded.length, 2);

      await container.read(heldTicketsProvider.notifier).remove(first.id);
      expect(container.read(heldTicketsProvider).requireValue.length, 1);

      container = newContainer();
      expect((await container.read(heldTicketsProvider.future)).length, 1);
    });

    test('ignores unreadable storage instead of failing', () async {
      await SharedPreferencesAsync().setString('held_tickets_v1', '{not json');
      final container = newContainer();
      expect(await container.read(heldTicketsProvider.future), isEmpty);
    });

    test('skips one corrupt ticket but keeps the rest', () async {
      final good = HeldTicket(
        id: 'good',
        label: '',
        savedAt: DateTime.utc(2026, 12, 16),
        savedBy: '',
        sale: sale([lineItem('a')]),
      );
      await SharedPreferencesAsync().setString(
        'held_tickets_v1',
        jsonEncode([
          {'id': 'broken'},
          good.toJson(),
        ]),
      );

      final container = newContainer();
      final tickets = await container.read(heldTicketsProvider.future);
      expect(tickets.map((t) => t.id), ['good']);
    });
  });
}
