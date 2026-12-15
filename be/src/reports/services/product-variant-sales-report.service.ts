import { Injectable } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { SalesOrderItem } from '../../sales-orders/entities/sales-order-item.entity';
import { SalesReportQueryDto } from '../dto/sales-report-query.dto';
import { ProductVariantSalesDataItemDto } from '../dto/product-variant-sales-response.dto';
import { STATUS_FILTER } from '../reports.constants';
import type { ProductVariantSalesRawRow } from '../reports.interface';
import { toProductVariantSalesItemDto } from '../mapper/product-variant-sales-report.mapper';
import { BaseReportService } from './base-report.service';

/**
 * Sales report grouped by product variant (e.g. Ice, Hot, Cold).
 * totalSales = SUM(item_total_amount - refunds); quantity = SUM(qty).
 * Main menu lines only (add-ons excluded).
 */
@Injectable()
export class ProductVariantSalesReportService extends BaseReportService<
  SalesReportQueryDto,
  ProductVariantSalesDataItemDto[]
> {
  constructor(
    @InjectRepository(SalesOrderItem)
    private readonly salesOrderItemRepository: Repository<SalesOrderItem>,
  ) {
    super();
  }

  async getReport(query: SalesReportQueryDto): Promise<ProductVariantSalesDataItemDto[]> {
    const qb = this.salesOrderItemRepository
      .createQueryBuilder('soi')
      .innerJoin('soi.salesOrder', 'so')
      .innerJoin('soi.productVariant', 'pv')
      .innerJoin('pv.product', 'p')
      .select('pv.id', 'id')
      .addSelect('p.id', 'productId')
      .addSelect('p.name', 'productName')
      .addSelect('pv.name', 'variantName')
      .addSelect(
        `SUM(soi.item_total_amount - COALESCE((SELECT SUM(ri.refund_amount) FROM refund_items ri WHERE ri.sales_order_item_id = soi.id), 0))`,
        'totalSales',
      )
      .addSelect('SUM(soi.qty)', 'quantity')
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('soi.add_on = :addOn', { addOn: false })
      .andWhere('so.so_date BETWEEN :startDate AND :endDate', {
        startDate: query.startDate,
        endDate: query.endDate,
      })
      .groupBy('pv.id')
      .addGroupBy('p.id')
      .addGroupBy('p.name')
      .addGroupBy('pv.name')
      .orderBy('SUM(soi.item_total_amount)', query.sort ?? 'DESC');

    const rawRows = await qb.getRawMany<ProductVariantSalesRawRow>();
    return rawRows.map((row) => toProductVariantSalesItemDto(row));
  }
}
