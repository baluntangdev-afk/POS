import 'package:dart_mappable/dart_mappable.dart';

part 'cashier_x_reading_dto.mapper.dart';

@MappableClass()
class NameAmountDto with NameAmountDtoMappable {
  const NameAmountDto({required this.name, required this.amount});

  final String name;
  final double amount;
}

@MappableClass()
class PaymentLedgerEntryDto with PaymentLedgerEntryDtoMappable {
  const PaymentLedgerEntryDto({required this.time, required this.reference, required this.amount});

  final String time;
  final String? reference;
  final double amount;
}

@MappableClass()
class PaymentLedgerDto with PaymentLedgerDtoMappable {
  const PaymentLedgerDto({
    required this.name,
    required this.total,
    required this.count,
    required this.entries,
  });

  final String name;
  final double total;
  final int count;
  final List<PaymentLedgerEntryDto> entries;
}

@MappableClass()
class CashierXReadingDto with CashierXReadingDtoMappable {
  const CashierXReadingDto({
    this.id,
    required this.cashierName,
    required this.terminalName,
    required this.periodStart,
    required this.periodEnd,
    required this.reportGeneratedAt,
    required this.salesByPaymentMethod,
    required this.paymentLedgers,
    required this.totalSales,
    required this.totalTransactions,
    required this.completedTransactions,
    required this.voidedTransactions,
    required this.refundedTransactions,
    required this.discounts,
    required this.totalDiscounts,
    required this.vatSales,
    required this.vatAmount,
    required this.vatExemptSales,
    required this.cashCollected,
    required this.averageSale,
    required this.highestSale,
    required this.lowestSale,
    required this.totalQuantitySold,
    this.openingCash,
    this.expectedCashInDrawer,
  });

  final String? id;
  final String cashierName;
  final String terminalName;
  final String? periodStart;
  final String? periodEnd;
  final String reportGeneratedAt;
  final List<NameAmountDto> salesByPaymentMethod;
  final List<PaymentLedgerDto> paymentLedgers;
  final double totalSales;
  final int totalTransactions;
  final int completedTransactions;
  final int voidedTransactions;
  final int refundedTransactions;
  final List<NameAmountDto> discounts;
  final double totalDiscounts;
  final double vatSales;
  final double vatAmount;
  final double vatExemptSales;
  final double cashCollected;

  /// Cash fund declared before the shift; null when none was declared (and on
  /// snapshots closed before this field existed).
  final double? openingCash;
  final double? expectedCashInDrawer;
  final double averageSale;
  final double highestSale;
  final double lowestSale;
  final int totalQuantitySold;

  static const fromJson = CashierXReadingDtoMapper.fromJson;
}

@MappableClass()
class CashierXReadingHistoryItemDto with CashierXReadingHistoryItemDtoMappable {
  const CashierXReadingHistoryItemDto({
    required this.id,
    required this.periodStart,
    required this.periodEnd,
    required this.generatedAt,
    required this.totalSales,
    required this.completedTransactions,
  });

  final String id;
  final String? periodStart;
  final String? periodEnd;
  final String generatedAt;
  final double totalSales;
  final int completedTransactions;

  static const fromJson = CashierXReadingHistoryItemDtoMapper.fromJson;
}
