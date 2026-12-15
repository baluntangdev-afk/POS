import { ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { EventEmitter2 } from '@nestjs/event-emitter';
import { InjectRepository } from '@nestjs/typeorm';
import { EntityManager, Repository } from 'typeorm';
import { SalesOrder } from '../../sales-orders/entities/sales-order.entity';
import { SalesOrderItem } from '../../sales-orders/entities/sales-order-item.entity';
import { SalesOrderDiscount } from '../../sales-orders/entities/sales-order-discount.entity';
import { Payment } from '../../payments/entities/payment.entity';
import { User } from '../../users/entities/user.entity';
import { UsersService } from '../../users/users.service';
import { SalesOrderStatus } from '../../sales-orders/sales-orders.enum';
import { ZReading } from '../entities/z-reading.entity';
import { VAT_EXEMPT_DISCOUNT_NAME_PATTERNS } from '../../sales-orders/services/sales-order-calculation.service';
import { STATUS_FILTER } from '../reports.constants';
import {
  ZReadingHistoryItemDto,
  ZReadingMenuSamplePreviewDto,
  ZReadingResponseDto,
} from '../dto/z-reading-response.dto';
import { ZReadingReportMapper, ZReadingRawInputs } from '../mapper/z-reading-report.mapper';
import { BaseReportService } from './base-report.service';
import type { PaginatedQueryParams, PaginatedResult } from '../../utils/pagination/interfaces';
import type {
  CashierQuantityRawRow,
  CashierRefundedRawRow,
  CashierSalesTotalsRawRow,
  CashierTaxRawRow,
  CashierVatExemptRawRow,
  CashierVoidedRawRow,
  CategorySalesRawRow,
  NameAmountRawRow,
  ZReadingCashierBreakdownRawRow,
} from '../reports.interface';
import { ReportClosedEvent, ReportEvents } from '../events/report-closed.event';

/**
 * Z-Reading: store-wide, supervisor-authorized close of all cashiers' unreported transactions,
 * with a never-resetting grand cumulative total and a sequential Z-counter. Unlike X-Reading and
 * the Cashier Daily Report, this is not scoped to a single cashier.
 */
@Injectable()
export class ZReadingReportService extends BaseReportService<User, ZReadingResponseDto> {
  constructor(
    @InjectRepository(SalesOrder)
    private readonly salesOrderRepository: Repository<SalesOrder>,
    @InjectRepository(ZReading)
    private readonly zReadingRepository: Repository<ZReading>,
    private readonly usersService: UsersService,
    private readonly eventEmitter: EventEmitter2,
  ) {
    super();
  }

  async getReport(causer: User): Promise<ZReadingResponseDto> {
    // Z-Reading is store-wide, not scoped to the requesting cashier; `causer` is accepted only
    // to satisfy BaseReportService's signature.
    void causer;
    return this.computeReport(new Date(), this.salesOrderRepository.manager);
  }

  async getRandomMenuSamplePreview(causer: User): Promise<ZReadingMenuSamplePreviewDto> {
    void causer;

    const requestTime = new Date();
    const manager = this.salesOrderRepository.manager;
    const orderIds = await this.getUnreportedCompletedOrderIds(requestTime, manager);
    const sampledOrderIds = pickRandomSample(orderIds, 0.4);
    const report = await this.computeReport(requestTime, manager, sampledOrderIds);

    return ZReadingReportMapper.toMenuSamplePreviewFromOrders(
      report,
      orderIds.length,
      sampledOrderIds.length,
    );
  }

  /**
   * Closes the current store-wide unreported window: verifies the supervisor/admin PIN,
   * recomputes the report, persists it as a snapshot (with the next Z-counter and the grand
   * total's new ending balance), and marks every covered transaction `done_z_reading = true`
   * with `z_reading_id` set to the new report's id — all inside one transaction.
   */
  async closeReport(causer: User, authorizerId: string, pin: string): Promise<ZReadingResponseDto> {
    await this.usersService.verifyPin(authorizerId, pin);

    const result = await this.salesOrderRepository.manager.transaction(async (manager) => {
      const requestTime = new Date();

      const authorizer = await manager.findOne(User, { where: { userId: authorizerId } });
      if (authorizer == null) {
        throw new NotFoundException('Authorizer user not found');
      }

      const dto = await this.computeReport(requestTime, manager);

      if (dto.periodStart == null) {
        throw new ConflictException('No unreported transactions to close store-wide.');
      }

      const [{ nextval }] = await manager.query<[{ nextval: string }]>(
        `SELECT nextval('z_readings_z_counter_seq') as nextval`,
      );
      const zCounter = parseInt(nextval, 10);

      const zReadingRepository = manager.getRepository(ZReading);
      const report = await zReadingRepository.save(
        zReadingRepository.create({
          zCounter,
          periodStart: new Date(dto.periodStart),
          periodEnd: dto.periodEnd ? new Date(dto.periodEnd) : null,
          generatedAt: requestTime,
          closedBy: { id: causer.id } as User,
          authorizedBy: { id: authorizer.id } as User,
          beginningBalance: dto.beginningBalance.toFixed(2),
          endingBalance: dto.endingBalance.toFixed(2),
          snapshot: dto as unknown as Record<string, unknown>,
        }),
      );

      await manager.query(
        `UPDATE sales_orders
         SET done_z_reading = true, z_reading_id = $1
         WHERE done_z_reading = false AND so_date <= $2`,
        [report.id, requestTime],
      );

      const closedByName = `${causer.firstName} ${causer.lastName}`.trim();
      const authorizedByName = `${authorizer.firstName} ${authorizer.lastName}`.trim();

      return { ...dto, id: report.id, zCounter, closedByName, authorizedByName };
    });

    this.eventEmitter.emit(
      ReportEvents.REPORT_CLOSED,
      new ReportClosedEvent(
        'z_reading',
        String(result.id),
        result as unknown as Record<string, unknown>,
      ),
    );
    return result;
  }

  async getHistory(query: PaginatedQueryParams): Promise<PaginatedResult<ZReadingHistoryItemDto>> {
    const page = query.page ?? 1;
    const limit = query.limit ?? 10;

    const [rows, total] = await this.zReadingRepository
      .createQueryBuilder('z')
      .orderBy('z.generated_at', 'DESC')
      .skip((page - 1) * limit)
      .take(limit)
      .getManyAndCount();

    return { data: rows.map(toHistoryItemDto), total, page, limit };
  }

  async getHistoryDetail(id: string): Promise<ZReadingResponseDto> {
    const report = await this.zReadingRepository.findOne({ where: { id } });
    if (report == null) {
      throw new NotFoundException(`Z-Reading ${id} not found.`);
    }
    return { ...(report.snapshot as unknown as ZReadingResponseDto), id: report.id };
  }

  private async computeReport(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<ZReadingResponseDto> {
    const [
      latestOrder,
      paymentRows,
      categoryRows,
      discountRows,
      salesTotals,
      voided,
      refunded,
      tax,
      vatExempt,
      quantity,
      cashierBreakdownRows,
      beginningBalance,
    ] = await Promise.all([
      this.getLatestOrder(manager, orderIds),
      this.getPaymentBreakdown(requestTime, manager, orderIds),
      this.getSalesByCategory(requestTime, manager, orderIds),
      this.getDiscountBreakdown(requestTime, manager, orderIds),
      this.getSalesTotals(requestTime, manager, orderIds),
      this.getVoidedCount(requestTime, manager, orderIds),
      this.getRefundedCount(requestTime, manager, orderIds),
      this.getTax(requestTime, manager, orderIds),
      this.getVatExemptSales(requestTime, manager, orderIds),
      this.getQuantitySold(requestTime, manager, orderIds),
      this.getSalesByCashier(requestTime, manager, orderIds),
      this.getPreviousEndingBalance(manager),
    ]);

    const terminalName =
      latestOrder?.createdBy.posTerminal?.legalName ??
      latestOrder?.createdBy.posTerminal?.kioskId ??
      'Unassigned';

    const raw: ZReadingRawInputs = {
      terminalName,
      paymentRows,
      categoryRows,
      discountRows,
      salesTotals,
      voided,
      refunded,
      tax,
      vatExempt,
      quantity,
      cashierBreakdownRows,
      beginningBalance,
    };
    return ZReadingReportMapper.toDto(raw);
  }

  private async getUnreportedCompletedOrderIds(
    requestTime: Date,
    manager: EntityManager,
  ): Promise<string[]> {
    const rows = await manager
      .createQueryBuilder(SalesOrder, 'so')
      .select('so.id', 'id')
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime })
      .getRawMany<{ id: string }>();
    return rows.map((row) => row.id);
  }

  private getLatestOrder(
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<SalesOrder | null> {
    const qb = manager
      .createQueryBuilder(SalesOrder, 'so')
      .leftJoinAndSelect('so.createdBy', 'createdBy')
      .leftJoinAndSelect('createdBy.posTerminal', 'posTerminal')
      .orderBy('so.created_at', 'DESC');
    applyOrderIdFilter(qb, orderIds);
    return qb.getOne();
  }

  private async getPreviousEndingBalance(manager: EntityManager): Promise<number> {
    const latest = await manager
      .getRepository(ZReading)
      .createQueryBuilder('z')
      .orderBy('z.generated_at', 'DESC')
      .getOne();
    return latest ? parseFloat(latest.endingBalance) : 0;
  }

  private getPaymentBreakdown(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<NameAmountRawRow[]> {
    const qb = manager
      .createQueryBuilder(Payment, 'p')
      .innerJoin('p.salesOrder', 'so')
      .select(`COALESCE(p.payment_method_name, p.payment_method::text)`, 'name')
      .addSelect(
        `SUM(so.final_total_amount - COALESCE((SELECT SUM(r.total_refund_amount) FROM refunds r WHERE r.original_sales_order_id = so.id), 0))`,
        'amount',
      )
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime })
      .groupBy(`COALESCE(p.payment_method_name, p.payment_method::text)`);
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawMany<NameAmountRawRow>();
  }

  private getSalesByCategory(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<CategorySalesRawRow[]> {
    const qb = manager
      .createQueryBuilder(SalesOrderItem, 'soi')
      .innerJoin('soi.salesOrder', 'so')
      .leftJoin('soi.productVariant', 'pv')
      .leftJoin('pv.product', 'p')
      .leftJoin('p.productGroup', 'pg')
      .select(`COALESCE(pg.name, 'Uncategorized')`, 'name')
      .addSelect('SUM(soi.item_total_amount)', 'amount')
      .addSelect('SUM(soi.qty)', 'quantity')
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime })
      .groupBy(`COALESCE(pg.name, 'Uncategorized')`);
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawMany<CategorySalesRawRow>();
  }

  private getDiscountBreakdown(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<NameAmountRawRow[]> {
    const qb = manager
      .createQueryBuilder(SalesOrderDiscount, 'sod')
      .innerJoin('sod.discount', 'd')
      .innerJoin('sod.salesOrder', 'so')
      .select('d.name', 'name')
      .addSelect('SUM(sod.applied_amount)', 'amount')
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime })
      .groupBy('d.name');
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawMany<NameAmountRawRow>();
  }

  private getSalesTotals(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<CashierSalesTotalsRawRow | undefined> {
    const qb = manager
      .createQueryBuilder(SalesOrder, 'so')
      .select(
        `SUM(so.final_total_amount - COALESCE((SELECT SUM(r.total_refund_amount) FROM refunds r WHERE r.original_sales_order_id = so.id), 0))`,
        'totalSales',
      )
      .addSelect('SUM(so.discount_amount)', 'totalDiscounts')
      .addSelect('COUNT(so.id)', 'completedTransactions')
      .addSelect('MIN(so.so_date)', 'periodStart')
      .addSelect('MAX(so.so_date)', 'periodEnd')
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime });
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawOne<CashierSalesTotalsRawRow>();
  }

  private getVoidedCount(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<CashierVoidedRawRow | undefined> {
    const qb = manager
      .createQueryBuilder(SalesOrder, 'so')
      .select('COUNT(so.id)', 'voidedTransactions')
      .where('so.status = :voidedStatus', { voidedStatus: SalesOrderStatus.CANCELLED })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime });
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawOne<CashierVoidedRawRow>();
  }

  private getRefundedCount(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<CashierRefundedRawRow | undefined> {
    const qb = manager
      .createQueryBuilder(SalesOrder, 'so')
      .select('COUNT(so.id)', 'refundedTransactions')
      .where('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime })
      .andWhere('EXISTS (SELECT 1 FROM refunds r WHERE r.original_sales_order_id = so.id)');
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawOne<CashierRefundedRawRow>();
  }

  private getTax(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<CashierTaxRawRow | undefined> {
    const qb = manager
      .createQueryBuilder(SalesOrderItem, 'soi')
      .innerJoin('soi.salesOrder', 'so')
      .select('SUM(soi.vat_exclusive_amount)', 'vatSales')
      .addSelect('SUM(soi.vat_amount)', 'vatAmount')
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime })
      .andWhere(
        `NOT EXISTS (SELECT 1 FROM so_discounts sod INNER JOIN discounts d ON d.id = sod.discount_id WHERE sod.sales_order_id = so.id AND d.name = :vatExemptName)`,
        { vatExemptName: VAT_EXEMPT_DISCOUNT_NAME_PATTERNS },
      );
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawOne<CashierTaxRawRow>();
  }

  private getVatExemptSales(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<CashierVatExemptRawRow | undefined> {
    const qb = manager
      .createQueryBuilder(SalesOrder, 'so')
      .select('SUM(so.final_total_amount)', 'vatExemptSales')
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime })
      .andWhere(
        `EXISTS (SELECT 1 FROM so_discounts sod INNER JOIN discounts d ON d.id = sod.discount_id WHERE sod.sales_order_id = so.id AND d.name = :vatExemptName)`,
        { vatExemptName: VAT_EXEMPT_DISCOUNT_NAME_PATTERNS },
      );
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawOne<CashierVatExemptRawRow>();
  }

  private getQuantitySold(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<CashierQuantityRawRow | undefined> {
    const qb = manager
      .createQueryBuilder(SalesOrderItem, 'soi')
      .innerJoin('soi.salesOrder', 'so')
      .select('SUM(soi.qty)', 'totalQuantitySold')
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime });
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawOne<CashierQuantityRawRow>();
  }

  private getSalesByCashier(
    requestTime: Date,
    manager: EntityManager,
    orderIds?: string[],
  ): Promise<ZReadingCashierBreakdownRawRow[]> {
    const qb = manager
      .createQueryBuilder(SalesOrder, 'so')
      .innerJoin('so.createdBy', 'u')
      .select('u.id', 'cashierId')
      .addSelect(`u.first_name || ' ' || u.last_name`, 'cashierName')
      .addSelect('COUNT(so.id)', 'transactionCount')
      .addSelect(
        `SUM(so.final_total_amount - COALESCE((SELECT SUM(r.total_refund_amount) FROM refunds r WHERE r.original_sales_order_id = so.id), 0))`,
        'salesTotal',
      )
      .where('so.status IN (:...statusFilter)', { statusFilter: STATUS_FILTER })
      .andWhere('so.done_z_reading = :doneZReading', { doneZReading: false })
      .andWhere('so.so_date <= :requestTime', { requestTime })
      .groupBy('u.id')
      .addGroupBy('u.first_name')
      .addGroupBy('u.last_name');
    applyOrderIdFilter(qb, orderIds);
    return qb.getRawMany<ZReadingCashierBreakdownRawRow>();
  }
}

function applyOrderIdFilter(
  qb: { andWhere: (clause: string, params?: Record<string, unknown>) => unknown },
  orderIds?: string[],
): void {
  if (orderIds == null) return;
  if (orderIds.length === 0) {
    qb.andWhere('1 = 0');
    return;
  }
  qb.andWhere('so.id IN (:...orderIds)', { orderIds });
}

/** Fisher-Yates sample of ceil(n * ratio) ids, keeping real order amounts untouched. */
function pickRandomSample(ids: string[], ratio: number): string[] {
  const pool = [...ids];
  for (let i = pool.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [pool[i], pool[j]] = [pool[j], pool[i]];
  }
  const sampleSize = Math.ceil(pool.length * ratio);
  return pool.slice(0, sampleSize);
}

function toHistoryItemDto(report: ZReading): ZReadingHistoryItemDto {
  const snapshot = report.snapshot as unknown as ZReadingResponseDto;
  return {
    id: report.id,
    zCounter: report.zCounter,
    periodStart: report.periodStart ? report.periodStart.toISOString() : null,
    periodEnd: report.periodEnd ? report.periodEnd.toISOString() : null,
    generatedAt: report.generatedAt.toISOString(),
    totalSales: snapshot.totalSales,
    endingBalance: parseFloat(report.endingBalance),
    completedTransactions: snapshot.completedTransactions,
  };
}
