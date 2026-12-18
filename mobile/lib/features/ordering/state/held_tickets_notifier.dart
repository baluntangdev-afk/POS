import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../entities/held_ticket.dart';
import '../entities/sale.dart';

/// Reads and writes parked tickets on this device.
class HeldTicketStore {
  const HeldTicketStore();

  static const _key = 'held_tickets_v1';

  Future<List<HeldTicket>> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List<Object?>;
      return [
        for (final entry in decoded)
          HeldTicket.fromJson((entry! as Map).cast<String, Object?>()),
      ];
    } catch (_) {
      // A damaged list must never block selling.
      return const [];
    }
  }

  Future<void> write(List<HeldTicket> tickets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode([for (final t in tickets) t.toJson()]));
  }
}

final heldTicketStoreProvider = Provider<HeldTicketStore>((ref) => const HeldTicketStore());

/// The saved ticket currently loaded in the cart, if any. It stays saved until
/// its sale is paid, cleared, or saved again, so a crash or restart mid-order
/// never loses it.
class OpenHeldTicketNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? id) => state = id;
}

final openHeldTicketProvider =
    NotifierProvider<OpenHeldTicketNotifier, String?>(OpenHeldTicketNotifier.new);

class HeldTicketsNotifier extends AsyncNotifier<List<HeldTicket>> {
  @override
  Future<List<HeldTicket>> build() => ref.watch(heldTicketStoreProvider).read();

  /// Parks [sale]. Throws [StateError] when the cart is empty. When the cart
  /// came from a saved ticket, that ticket is replaced instead of duplicated.
  Future<HeldTicket> save(Sale sale, {String name = ''}) async {
    if (sale.items.isEmpty) throw StateError('Nothing to save: the order is empty.');
    final replacing = ref.read(openHeldTicketProvider);
    final ticket = HeldTicket.fromSale(
      sale,
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
    );
    final next = [
      ticket,
      for (final t in await future)
        if (t.id != replacing) t,
    ];
    await ref.read(heldTicketStoreProvider).write(next);
    state = AsyncData(next);
    ref.read(openHeldTicketProvider.notifier).set(null);
    return ticket;
  }

  /// Marks [ticket] as loaded into the cart; it is hidden from the list but
  /// kept on disk until [finishOpen].
  void resume(HeldTicket ticket) =>
      ref.read(openHeldTicketProvider.notifier).set(ticket.id);

  /// The order loaded from a saved ticket was paid or cleared: drop the ticket.
  Future<void> finishOpen() async {
    final id = ref.read(openHeldTicketProvider);
    if (id == null) return;
    ref.read(openHeldTicketProvider.notifier).set(null);
    await remove(id);
  }

  Future<void> remove(String id) async {
    final next = [
      for (final t in await future)
        if (t.id != id) t,
    ];
    await ref.read(heldTicketStoreProvider).write(next);
    state = AsyncData(next);
  }
}

final heldTicketsProvider =
    AsyncNotifierProvider<HeldTicketsNotifier, List<HeldTicket>>(HeldTicketsNotifier.new);

/// Saved tickets to list, without the one currently loaded in the cart.
final visibleHeldTicketsProvider = Provider<AsyncValue<List<HeldTicket>>>((ref) {
  final openId = ref.watch(openHeldTicketProvider);
  return ref.watch(heldTicketsProvider).whenData(
        (tickets) => [
          for (final t in tickets)
            if (t.id != openId) t,
        ],
      );
});