import 'package:dart_mappable/dart_mappable.dart';

part 'product_variant_sales_dto.mapper.dart';

@MappableClass()
class ProductVariantSalesDto with ProductVariantSalesDtoMappable {
  const ProductVariantSalesDto({
    required this.id,
    required this.name,
    required this.productId,
    required this.productName,
    required this.variantName,
    required this.totalSales,
    required this.quantity,
  });

  final int id;
  final String name;
  final int productId;
  final String productName;
  final String variantName;
  final double totalSales;
  final double quantity;

  static const fromJson = ProductVariantSalesDtoMapper.fromJson;
}
