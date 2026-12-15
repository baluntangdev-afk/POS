import '../../../data/backend_api/schemas/product_variant_sales_dto.dart';
import '../entities/product_variant_sales.dart';
import '../entities/sales_data_item.dart';
import '../enums/sales_data_item_type.dart';

extension ProductVariantSalesDtoMapper on ProductVariantSalesDto {
  ProductVariantSales get toEntity => ProductVariantSales(
    id: id,
    name: name,
    productId: productId,
    productName: productName,
    variantName: variantName,
    totalSales: totalSales,
    quantity: quantity,
  );

  SalesDataItem get toSalesDataItem => SalesDataItem(
    id: id,
    name: name,
    totalSales: totalSales,
    type: SalesDataItemType.productVariant,
  );
}
