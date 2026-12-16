import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../data/shared_preferences/shared_preferences.dart';
import '../../../utils/uuidv7.dart';
import '../entities/held_ticket.dart';
import '../entities/sale.dart';

const _storageKey = 'held_tickets_v1';

/// Tickets parked on this device (survive an app restart, never sent to the backend).
final heldTicketsProvider = AsyncNotifierProvider<HeldTicketsNotifier, List<HeldTicket>>(
  HeldTicketsNotifier.new,
  name: 'heldTicketsProvider',
);

class HeldTicketsNotifier extends AsyncNotifier<List<HeldTicket>> {
  @override
  Future<List<HeldTicket>> build() => _load();

  Future<List<HeldTicket>> _load() async {
    final raw = await ref.read(sharedPreferencesProvider).getString(_storageKey);
    if (raw == null || raw.isEmpty) return const [];

    final List<dynamic> decoded;
    try {
      decoded = jsonDecode(raw) as List<dynamic>;
    } catch (error) {
      debugPrint('Held tickets: unreadable storage, ignoring it ($error)');
      return const [];
    }

    final tickets = <HeldTicket>[];
    for (final entry in decoded) {
      try {
        tickets.add(HeldTicket.fromJson(entry as Map<String, dynamic>));
      } catch (error) {
        // One bad entry must not hide the rest.
        debugPrint('Held tickets: skipping unreadable ticket ($error)');
      }
    }
    tickets.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return tickets;
  }

  Future<void> _persist(List<HeldTicket> tickets) async {
    await ref
        .read(sharedPreferencesProvider)
        .setString(_storageKey, jsonEncode(tickets.map((t) => t.toJson()).toList()));
    state = AsyncData(tickets);
  }

  /// Parks [sale] as a new ticket. Returns the saved ticket.
  Future<HeldTicket> hold({required Sale sale, required String savedBy, String label = ''}) async {
    final current = await future;
    final ticket = HeldTicket(
      id: UuidV7.generate(),
      label: label.trim(),
      savedAt: DateTime.now(),
      savedBy: savedBy,
      sale: sale,
    );
    await _persist([ticket, ...current]);
    return ticket;
  }

  Future<void> remove(String ticketId) async {
    final current = await future;
    await _persist(current.where((t) => t.id != ticketId).toList());
  }
}
