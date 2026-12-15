import 'dart:convert';

import 'package:dart_mappable/dart_mappable.dart';

import 'cashier_x_reading_dto.dart';

part 'z_reading_dto.mapper.dart';

@MappableClass()
class CategorySalesDto with CategorySalesDtoMappable {
  const CategorySalesDto({required this.name, required this.amount, this.quantity = 0});

  final String name;
  final double amount;
  final int quantity;
}

@MappableClass()
class ZReadingCashierBreakdownDto with ZReadingCashierBreakdownDtoMappable {
  const ZReadingCashierBreakdownDto({
    required this.cashierId,
    required this.cashierName,
    required this.transactionCount,
    required this.salesTotal,
  });

  final int cashierId;
  final String cashierName;
  final int transactionCount;
  final double salesTotal;
}

@MappableClass()
class ZReadingDto with ZReadingDtoMappable {
  const ZReadingDto({
    this.id,
    this.zCounter,
    required this.terminalName,
    this.closedByName,
    this.authorizedByName,
    required this.periodStart,
    required this.periodEnd,
    required this.reportGeneratedAt,
    required this.beginningBalance,
    required this.endingBalance,
    required this.salesByPaymentMethod,
    required this.salesByCategory,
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
    required this.totalQuantitySold,
    required this.salesByCashier,
  });

  final String? id;
  final int? zCounter;
  final String terminalName;
  final String? closedByName;
  final String? authorizedByName;
  final String? periodStart;
  final String? periodEnd;
  final String reportGeneratedAt;
  final double beginningBalance;
  final double endingBalance;
  final List<NameAmountDto> salesByPaymentMethod;
  final List<CategorySalesDto> salesByCategory;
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
  final int totalQuantitySold;
  final List<ZReadingCashierBreakdownDto> salesByCashier;

  static const fromJson = ZReadingDtoMapper.fromJson;
}

class ZReadingMenuSamplePreviewDto {
  const ZReadingMenuSamplePreviewDto({
    required this.reportType,
    required this.isOfficial,
    required this.selectionMethod,
    required this.includedPercentage,
    required this.sourceOrderCount,
    required this.includedOrderCount,
    required this.terminalName,
    required this.periodStart,
    required this.periodEnd,
    required this.reportGeneratedAt,
    required this.beginningBalance,
    required this.endingBalance,
    required this.salesByPaymentMethod,
    required this.salesByCategory,
    required this.totalMenuSales,
    required this.totalSales,
    required this.totalMenuQuantity,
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
    required this.totalQuantitySold,
    required this.salesByCashier,
    required this.note,
  });

  final String reportType;
  final bool isOfficial;
  final String selectionMethod;
  final int includedPercentage;
  final int sourceOrderCount;
  final int includedOrderCount;
  final String terminalName;
  final String? periodStart;
  final String? periodEnd;
  final String reportGeneratedAt;
  final double beginningBalance;
  final double endingBalance;
  final List<NameAmountDto> salesByPaymentMethod;
  final List<CategorySalesDto> salesByCategory;
  final double totalMenuSales;
  final double totalSales;
  final int totalMenuQuantity;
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
  final int totalQuantitySold;
  final List<ZReadingCashierBreakdownDto> salesByCashier;
  final String note;

  static ZReadingMenuSamplePreviewDto fromJson(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    if (data['reportType'] != 'MENU_SAMPLE_PREVIEW' ||
        data['isOfficial'] != false ||
        data['selectionMethod'] != 'RANDOM') {
      throw const FormatException('Invalid menu sample preview response');
    }

    List<NameAmountDto> parseNameAmounts(String key) =>
        ((data[key] as List<dynamic>?) ?? const [])
            .map((entry) => NameAmountDtoMapper.fromMap(entry as Map<String, dynamic>))
            .toList();

    return ZReadingMenuSamplePreviewDto(
      reportType: data['reportType'] as String,
      isOfficial: data['isOfficial'] as bool,
      selectionMethod: data['selectionMethod'] as String,
      includedPercentage: data['includedPercentage'] as int,
      sourceOrderCount: data['sourceOrderCount'] as int? ?? data['sourceCategoryCount'] as int? ?? 0,
      includedOrderCount:
          data['includedOrderCount'] as int? ?? data['includedCategoryCount'] as int? ?? 0,
      terminalName: data['terminalName'] as String? ?? '',
      periodStart: data['periodStart'] as String?,
      periodEnd: data['periodEnd'] as String?,
      reportGeneratedAt: data['reportGeneratedAt'] as String? ?? DateTime.now().toIso8601String(),
      beginningBalance: (data['beginningBalance'] as num?)?.toDouble() ?? 0,
      endingBalance: (data['endingBalance'] as num?)?.toDouble() ?? 0,
      salesByPaymentMethod: parseNameAmounts('salesByPaymentMethod'),
      salesByCategory:
          ((data['salesByCategory'] as List<dynamic>?) ?? const [])
              .map((entry) => CategorySalesDtoMapper.fromMap(entry as Map<String, dynamic>))
              .toList(),
      totalMenuSales: (data['totalMenuSales'] as num).toDouble(),
      totalSales: (data['totalSales'] as num?)?.toDouble() ?? (data['totalMenuSales'] as num).toDouble(),
      totalMenuQuantity: data['totalMenuQuantity'] as int,
      totalTransactions: data['totalTransactions'] as int? ?? 0,
      completedTransactions: data['completedTransactions'] as int? ?? 0,
      voidedTransactions: data['voidedTransactions'] as int? ?? 0,
      refundedTransactions: data['refundedTransactions'] as int? ?? 0,
      discounts: parseNameAmounts('discounts'),
      totalDiscounts: (data['totalDiscounts'] as num?)?.toDouble() ?? 0,
      vatSales: (data['vatSales'] as num?)?.toDouble() ?? 0,
      vatAmount: (data['vatAmount'] as num?)?.toDouble() ?? 0,
      vatExemptSales: (data['vatExemptSales'] as num?)?.toDouble() ?? 0,
      cashCollected: (data['cashCollected'] as num?)?.toDouble() ?? 0,
      totalQuantitySold: data['totalQuantitySold'] as int? ?? data['totalMenuQuantity'] as int,
      salesByCashier:
          ((data['salesByCashier'] as List<dynamic>?) ?? const [])
              .map(
                (entry) => ZReadingCashierBreakdownDtoMapper.fromMap(entry as Map<String, dynamic>),
              )
              .toList(),
      note: data['note'] as String,
    );
  }
}

@MappableClass()
class ZReadingHistoryItemDto with ZReadingHistoryItemDtoMappable {
  const ZReadingHistoryItemDto({
    required this.id,
    required this.zCounter,
    required this.periodStart,
    required this.periodEnd,
    required this.generatedAt,
    required this.totalSales,
    required this.endingBalance,
    required this.completedTransactions,
  });

  final String id;
  final int zCounter;
  final String? periodStart;
  final String? periodEnd;
  final String generatedAt;
  final double totalSales;
  final double endingBalance;
  final int completedTransactions;

  static const fromJson = ZReadingHistoryItemDtoMapper.fromJson;
}
