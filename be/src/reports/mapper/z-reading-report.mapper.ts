import { toDecimalNumber } from '../../utils/calculation.helper';
import { NameAmountDto } from '../dto/cashier-x-reading-response.dto';
import {
  CategorySalesDto,
  ZReadingCashierBreakdownDto,
  ZReadingMenuSamplePreviewDto,
  ZReadingResponseDto,
} from '../dto/z-reading-response.dto';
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

/** Inputs gathered by ZReadingReportService before mapping to the response DTO. */
export interface ZReadingRawInputs {
  terminalName: string;
  paymentRows: NameAmountRawRow[];
  categoryRows: CategorySalesRawRow[];
  discountRows: NameAmountRawRow[];
  salesTotals: CashierSalesTotalsRawRow | undefined;
  voided: CashierVoidedRawRow | undefined;
  refunded: CashierRefundedRawRow | undefined;
  tax: CashierTaxRawRow | undefined;
  vatExempt: CashierVatExemptRawRow | undefined;
  quantity: CashierQuantityRawRow | undefined;
  cashierBreakdownRows: ZReadingCashierBreakdownRawRow[];
  beginningBalance: number;
}

const MENU_SAMPLE_RATIO = 0.4;
const MENU_SAMPLE_PERCENTAGE = MENU_SAMPLE_RATIO * 100;

/**
 * Maps the parallel query results for the store-wide Z-Reading report into a single response
 * DTO. All money/count fields default to 0 when the underlying query returned no rows.
 */
export class ZReadingReportMapper {
  static toDto(
    raw: ZReadingRawInputs,
    id: string | null = null,
    zCounter: number | null = null,
    closedByName: string | null = null,
    authorizedByName: string | null = null,
  ): ZReadingResponseDto {
    const salesByPaymentMethod = raw.paymentRows.map(toNameAmountDto);
    const salesByCategory = raw.categoryRows.map(toCategorySalesDto);
    const discounts = raw.discountRows.map(toNameAmountDto);

    const completedTransactions = toDecimalNumber(raw.salesTotals?.completedTransactions, 0);
    const voidedTransactions = toDecimalNumber(raw.voided?.voidedTransactions, 0);
    const cashCollected = salesByPaymentMethod.find((row) => row.name === 'Cash')?.amount ?? 0;
    const totalSales = toDecimalNumber(raw.salesTotals?.totalSales);
    const beginningBalance = toDecimalNumber(raw.beginningBalance);

    return {
      id,
      zCounter,
      terminalName: raw.terminalName,
      closedByName,
      authorizedByName,
      periodStart: toIsoOrNull(raw.salesTotals?.periodStart),
      periodEnd: toIsoOrNull(raw.salesTotals?.periodEnd),
      reportGeneratedAt: new Date().toISOString(),
      beginningBalance,
      endingBalance: beginningBalance + totalSales,
      salesByPaymentMethod,
      salesByCategory,
      totalSales,
      totalTransactions: completedTransactions + voidedTransactions,
      completedTransactions,
      voidedTransactions,
      refundedTransactions: toDecimalNumber(raw.refunded?.refundedTransactions, 0),
      discounts,
      totalDiscounts: toDecimalNumber(raw.salesTotals?.totalDiscounts),
      vatSales: toDecimalNumber(raw.tax?.vatSales),
      vatAmount: toDecimalNumber(raw.tax?.vatAmount),
      vatExemptSales: toDecimalNumber(raw.vatExempt?.vatExemptSales),
      cashCollected,
      totalQuantitySold: toDecimalNumber(raw.quantity?.totalQuantitySold, 0),
      salesByCashier: toSalesByCashier(raw.cashierBreakdownRows),
    };
  }

  /**
   * Wraps a report already computed from a random 40% order sample.
   * Amounts are the real order prices — nothing is scaled or adjusted.
   */
  static toMenuSamplePreviewFromOrders(
    dto: ZReadingResponseDto,
    sourceOrderCount: number,
    includedOrderCount: number,
  ): ZReadingMenuSamplePreviewDto {
    return {
      reportType: 'MENU_SAMPLE_PREVIEW' as const,
      isOfficial: false,
      selectionMethod: 'RANDOM' as const,
      includedPercentage: MENU_SAMPLE_PERCENTAGE,
      sourceOrderCount,
      includedOrderCount,
      terminalName: dto.terminalName,
      periodStart: dto.periodStart,
      periodEnd: dto.periodEnd,
      reportGeneratedAt: dto.reportGeneratedAt,
      beginningBalance: dto.beginningBalance,
      endingBalance: dto.endingBalance,
      salesByPaymentMethod: dto.salesByPaymentMethod,
      salesByCategory: dto.salesByCategory,
      totalMenuSales: dto.totalSales,
      totalSales: dto.totalSales,
      totalMenuQuantity: dto.totalQuantitySold,
      totalTransactions: dto.totalTransactions,
      completedTransactions: dto.completedTransactions,
      voidedTransactions: dto.voidedTransactions,
      refundedTransactions: dto.refundedTransactions,
      discounts: dto.discounts,
      totalDiscounts: dto.totalDiscounts,
      vatSales: dto.vatSales,
      vatAmount: dto.vatAmount,
      vatExemptSales: dto.vatExemptSales,
      cashCollected: dto.cashCollected,
      totalQuantitySold: dto.totalQuantitySold,
      salesByCashier: dto.salesByCashier,
      note: 'Non-official random 40% menu-order sample. Real prices. Not valid for financial closing.',
    };
  }

  /** @deprecated Prefer sampling orders via the service, then toMenuSamplePreviewFromOrders. */
  static toRandomMenuSamplePreview(dto: ZReadingResponseDto): ZReadingMenuSamplePreviewDto {
    return this.toMenuSamplePreviewFromOrders(
      dto,
      dto.completedTransactions,
      dto.completedTransactions,
    );
  }
}

function toNameAmountDto(row: NameAmountRawRow): NameAmountDto {
  return { name: row.name, amount: toDecimalNumber(row.amount) };
}

function toCategorySalesDto(row: CategorySalesRawRow): CategorySalesDto {
  return {
    name: row.name,
    amount: toDecimalNumber(row.amount),
    quantity: toDecimalNumber(row.quantity, 0),
  };
}

function toSalesByCashier(rows: ZReadingCashierBreakdownRawRow[]): ZReadingCashierBreakdownDto[] {
  return rows
    .map((row) => ({
      cashierId: row.cashierId,
      cashierName: row.cashierName,
      transactionCount: toDecimalNumber(row.transactionCount, 0),
      salesTotal: toDecimalNumber(row.salesTotal),
    }))
    .sort((a, b) => b.salesTotal - a.salesTotal);
}

function toIsoOrNull(value: Date | string | null | undefined): string | null {
  return value ? new Date(value).toISOString() : null;
}
