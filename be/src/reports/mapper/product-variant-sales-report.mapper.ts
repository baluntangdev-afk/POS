import { toDecimalNumber } from '../../utils/calculation.helper';
import { ProductVariantSalesDataItemDto } from '../dto/product-variant-sales-response.dto';
import type { ProductVariantSalesRawRow } from '../reports.interface';

/**
 * Maps a raw variant-sales row to ProductVariantSalesDataItemDto.
 */
export function toProductVariantSalesItemDto(
  row: ProductVariantSalesRawRow,
): ProductVariantSalesDataItemDto {
  const productName = row.productName ?? '';
  const variantName = row.variantName ?? '';
  const name =
    productName && variantName
      ? `${productName} - ${variantName}`
      : productName || variantName || 'Unknown';

  return {
    id: Number(row.id),
    name,
    productId: Number(row.productId),
    productName,
    variantName,
    totalSales: toDecimalNumber(row.totalSales),
    quantity: toDecimalNumber(row.quantity, 0),
  };
}
