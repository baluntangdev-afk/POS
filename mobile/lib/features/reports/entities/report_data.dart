import 'dart:convert';

import '../../../core/database/app_database.dart';

class PaymentBreakdown {
  final String method;
  final double total;
  final double percentage;

  const PaymentBreakdown({
    required this.method,
    required this.total,
    required this.percentage,
  });

  String get displayName => switch (method) {
        'cash' => 'Cash',
        'card' => 'Card',
        'ewallet' => 'E-Wallet',
        _ => method,
      };
}

class NameAmount {
  final String name;
  final double amount;
  const NameAmount({required this.name, required this.amount});
}

class PaymentLedgerEntry {
  final DateTime time;
  final String? reference;
  final double amount;
  const PaymentLedgerEntry({required this.time, required this.reference, required this.amount});
}

class PaymentLedgerDateGroup {
  final DateTime date;
  final List<PaymentLedgerEntry> entries;
  const PaymentLedgerDateGroup({required this.date, required this.entries});
}

/// Itemized per-payment-method ledger: every individual payment in the
/// period, groupable by calendar date. Mirrors kiosk's `PaymentLedger`.
class PaymentLedger {
  final String method;
  final List<PaymentLedgerEntry> entries;
  final double total;
  final int count;

  const PaymentLedger({
    required this.method,
    required this.entries,
    required this.total,
    required this.count,
  });

  String get displayName => switch (method) {
        'cash' => 'Cash',
        'card' => 'Card',
        'ewallet' => 'E-Wallet',
        _ => method,
      };

  /// Entries grouped by local calendar date, oldest date first.
  List<PaymentLedgerDateGroup> get entriesByDate {
    final groups = <DateTime, List<PaymentLedgerEntry>>{};
    for (final entry in entries) {
      final local = entry.time.toLocal();
      final dateKey = DateTime(local.year, local.month, local.day);
      groups.putIfAbsent(dateKey, () => []).add(entry);
    }
    final sortedDates = groups.keys.toList()..sort();
    return [
      for (final date in sortedDates)
        PaymentLedgerDateGroup(date: date, entries: groups[date]!..sort((a, b) => a.time.compareTo(b.time))),
    ];
  }

  static String encodeList(List<PaymentLedger> ledgers) => jsonEncode(ledgers
      .map((l) => {
            'method': l.method,
            'entries': l.entries
                .map((e) => {
                      'time': e.time.toIso8601String(),
                      'reference': e.reference,
                      'amount': e.amount,
                    })
                .toList(),
          })
      .toList());

  static List<PaymentLedger> decodeList(String json) {
    return (jsonDecode(json) as List).map((l) {
      final entries = (l['entries'] as List)
          .map((e) => PaymentLedgerEntry(
                time: DateTime.parse(e['time'] as String),
                reference: e['reference'] as String?,
                amount: (e['amount'] as num).toDouble(),
              ))
          .toList();
      return PaymentLedger(
        method: l['method'] as String,
        entries: entries,
        total: entries.fold(0.0, (s, e) => s + e.amount),
        count: entries.length,
      );
    }).toList();
  }
}

/// One paid online order (QR table order or Cartivo order) in a reading's
/// period. Those orders are paid outside the cashier screen, so they are not
/// sales on this device: readings list them separately and never add them to
/// the sales totals, VAT or cash-in-drawer figures.
class OnlineOrderEntry {
  final DateTime time;
  final String orderId;

  /// `qr_table` for a table QR order, anything else is a Cartivo order.
  final String source;

  /// How it was paid as Maya reports it (gcash, qrph, maya, card...).
  final String? method;

  /// Maya's reference number (QR orders); null when there is none.
  final String? reference;
  final double amount;

  const OnlineOrderEntry({
    required this.time,
    required this.orderId,
    required this.source,
    required this.method,
    required this.reference,
    required this.amount,
  });

  bool get isQr => source == 'qr_table';

  String get sourceLabel => isQr ? 'QR' : 'Cartivo';

  String? get methodLabel => switch (method) {
        null || '' => null,
        'gcash' => 'GCash',
        'qrph' => 'QR Ph',
        'maya' => 'Maya',
        'card' => 'Card',
        'shopeepay' => 'ShopeePay',
        'wechat' => 'WeChat Pay',
        final other => other,
      };

  /// "QR GCash #581209": the source, how it was paid, and the Maya reference
  /// (the order id when there is no reference).
  String get description {
    final parts = [sourceLabel, if (methodLabel != null) methodLabel!];
    return '${parts.join(' ')} #${reference ?? orderId}';
  }
}

/// Every paid online order of a reading's period, oldest first. Shown as its
/// own section on X/Z readings (screen, history and print); persisted with the
/// closed reading as JSON.
class OnlineOrdersLedger {
  final List<OnlineOrderEntry> entries;

  const OnlineOrdersLedger(this.entries);

  const OnlineOrdersLedger.empty() : entries = const [];

  bool get isEmpty => entries.isEmpty;
  int get count => entries.length;
  double get total => entries.fold(0.0, (s, e) => s + e.amount);

  /// Entries grouped by local calendar date, oldest date first.
  List<OnlineOrderDateGroup> get entriesByDate {
    final groups = <DateTime, List<OnlineOrderEntry>>{};
    for (final entry in entries) {
      final local = entry.time.toLocal();
      groups.putIfAbsent(DateTime(local.year, local.month, local.day), () => []).add(entry);
    }
    final sortedDates = groups.keys.toList()..sort();
    return [
      for (final date in sortedDates)
        OnlineOrderDateGroup(
          date: date,
          entries: groups[date]!..sort((a, b) => a.time.compareTo(b.time)),
        ),
    ];
  }

  static String encode(OnlineOrdersLedger ledger) => jsonEncode(ledger.entries
      .map((e) => {
            'time': e.time.toIso8601String(),
            'order_id': e.orderId,
            'source': e.source,
            'method': e.method,
            'reference': e.reference,
            'amount': e.amount,
          })
      .toList());

  /// Lenient: rows closed before this section existed hold `[]`, and anything
  /// unreadable decodes to an empty ledger rather than breaking the history.
  static OnlineOrdersLedger decode(String? json) {
    if (json == null || json.isEmpty) return const OnlineOrdersLedger.empty();
    try {
      final entries = <OnlineOrderEntry>[];
      for (final e in jsonDecode(json) as List) {
        entries.add(OnlineOrderEntry(
          time: DateTime.parse(e['time'] as String),
          orderId: e['order_id'] as String,
          source: e['source'] as String,
          method: e['method'] as String?,
          reference: e['reference'] as String?,
          amount: (e['amount'] as num).toDouble(),
        ));
      }
      return OnlineOrdersLedger(entries);
    } catch (_) {
      return const OnlineOrdersLedger.empty();
    }
  }
}

class OnlineOrderDateGroup {
  final DateTime date;
  final List<OnlineOrderEntry> entries;
  const OnlineOrderDateGroup({required this.date, required this.entries});
}

class TopProductData {
  final String name;
  final int quantity;
  final double total;
  const TopProductData({required this.name, required this.quantity, required this.total});
}

class ReportData {
  final double totalSales;
  final int transactionCount;
  final double averageOrder;
  final List<PaymentBreakdown> paymentBreakdown;
  final List<TopProductData> topProducts;
  final List<SalesTableData> recentSales;
  final DateTime from;
  final DateTime to;

  const ReportData({
    required this.totalSales,
    required this.transactionCount,
    required this.averageOrder,
    required this.paymentBreakdown,
    required this.topProducts,
    required this.recentSales,
    required this.from,
    required this.to,
  });
}
