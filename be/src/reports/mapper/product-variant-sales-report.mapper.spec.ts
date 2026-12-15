import { toProductVariantSalesItemDto } from './product-variant-sales-report.mapper';

describe('toProductVariantSalesItemDto', () => {
  it('combines product and variant names and formats money/qty', () => {
    const dto = toProductVariantSalesItemDto({
      id: 12,
      productId: 2,
      productName: 'Cafe Latte',
      variantName: 'Ice',
      totalSales: '700.5',
      quantity: '14',
    });

    expect(dto).toEqual({
      id: 12,
      name: 'Cafe Latte - Ice',
      productId: 2,
      productName: 'Cafe Latte',
      variantName: 'Ice',
      totalSales: 700.5,
      quantity: 14,
    });
  });
});
