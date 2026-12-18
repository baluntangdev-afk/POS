import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mobile/features/ordering/entities/held_ticket.dart';
import 'package:mobile/features/ordering/entities/line_item.dart';
import 'package:mobile/features/ordering/entities/sale.dart';
import 'package:mobile/features/ordering/state/held_tickets_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

LineItem _item() => const LineItem(
      id: '1',
      productId: 1,
      productName: 'Coffee',
      groupName: 'Drinks',
      imageUrl: null,
      basePrice: 50,
      quantity: 2,
      modifiers: [],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('round-trips a saved ticket through JSON', () {
    final ticket = HeldTicket.fromSale(
      Sale(type: 'dine_in', items: [_item()], createdAt: DateTime(2026, 1, 1)),
      id: 't1',
      name: 'Table 4',
    );
    final restored = HeldTicket.fromJson(ticket.toJson());
    expect(restored.name, 'Table 4');
    expect(restored.items.single.productName, 'Coffee');
    expect(restored.total, 100);
    expect(restored.toSale().items.single.quantity, 2);
  });

  test('save and remove update the stored list', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final sale = Sale(type: 'take_out', items: [_item()], createdAt: DateTime.now());
    final ticket = await container.read(heldTicketsProvider.notifier).save(sale, name: 'A');
    expect(container.read(heldTicketsProvider).value, hasLength(1));

    await container.read(heldTicketsProvider.notifier).remove(ticket.id);
    expect(container.read(heldTicketsProvider).value, isEmpty);
  });

  test('a resumed ticket stays saved until its order is paid', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(heldTicketsProvider.notifier);

    final sale = Sale(type: 'take_out', items: [_item()], createdAt: DateTime.now());
    final ticket = await notifier.save(sale, name: 'Table 1');
    notifier.resume(ticket);

    // Hidden from the list, but still on disk in case the app is closed.
    expect(container.read(visibleHeldTicketsProvider).value, isEmpty);
    expect(await const HeldTicketStore().read(), hasLength(1));

    await notifier.finishOpen();
    expect(container.read(heldTicketsProvider).value, isEmpty);
    expect(await const HeldTicketStore().read(), isEmpty);
    expect(container.read(openHeldTicketProvider), isNull);
  });

  test('saving a resumed order again replaces its ticket', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(heldTicketsProvider.notifier);

    final sale = Sale(type: 'take_out', items: [_item()], createdAt: DateTime.now());
    final first = await notifier.save(sale, name: 'Table 2');
    notifier.resume(first);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    final second = await notifier.save(sale, name: 'Table 2');

    final saved = container.read(heldTicketsProvider).value!;
    expect(saved.map((t) => t.id), [second.id]);
    expect(container.read(visibleHeldTicketsProvider).value, hasLength(1));
  });
}
