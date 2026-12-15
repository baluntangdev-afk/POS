import { ApiProperty } from '@nestjs/swagger';

/**
 * One product-variant row in the sales report (e.g. Ice / Hot / Cold for a menu item).
 */
export class ProductVariantSalesDataItemDto {
  @ApiProperty({ description: 'Product variant id', example: 12 })
  id: number;

  @ApiProperty({
    description: 'Display name as "Product - Variant"',
    example: 'Cafe Latte - Ice',
  })
  name: string;

  @ApiProperty({ description: 'Parent product id', example: 2 })
  productId: number;

  @ApiProperty({ description: 'Parent product name', example: 'Cafe Latte' })
  productName: string;

  @ApiProperty({ description: 'Variant name', example: 'Ice' })
  variantName: string;

  @ApiProperty({ description: 'Total sales for this variant in the period', example: 700 })
  totalSales: number;

  @ApiProperty({ description: 'Quantity sold (net of line qty)', example: 14 })
  quantity: number;
}
