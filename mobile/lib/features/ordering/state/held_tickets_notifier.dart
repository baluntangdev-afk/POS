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

class HeldTicketsNotifier extends AsyncNotifier<List<HeldTicket>> {
  @override
  Future<List<HeldTicket>> build() => ref.watch(heldTicketStoreProvider).read();

  /// Parks [sale]. Throws [StateError] when the cart is empty.
  Future<HeldTicket> save(Sale sale, {String name = ''}) async {
    if (sale.items.isEmpty) throw StateError('Nothing to save: the order is empty.');
    final ticket = HeldTicket.fromSale(
      sale,
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
    );
    final next = [ticket, ...(state.value ?? const <HeldTicket>[])];
    await ref.read(heldTicketStoreProvider).write(next);
    state = AsyncData(next);
    return ticket;
  }

  Future<void> remove(String id) async {
    final next = [
      for (final t in state.value ?? const <HeldTicket>[])
        if (t.id != id) t,
    ];
    await ref.read(heldTicketStoreProvider).write(next);
    state = AsyncData(next);
  }
}

final heldTicketsProvider =
    AsyncNotifierProvider<HeldTicketsNotifier, List<HeldTicket>>(HeldTicketsNotifier.new);
