import { SalesOrderStatus } from '../sales-orders/sales-orders.enum';

/** Dayjs format for date (e.g. 02/16/2026). */
export const DATE_FORMAT = 'MM/DD/YYYY';

/** Dayjs format for hour in 12h (e.g. 01:00 PM). */
export const HOUR_FORMAT = 'hh:mm A';

/** Status filter for sales orders. */
export const STATUS_FILTER = [SalesOrderStatus.CONFIRMED, SalesOrderStatus.COMPLETED];

/** Allowed sort directions for totalSales (product / product group reports). */
export const SORT_VALUES = ['DESC', 'ASC'] as const;

/** Sort direction for totalSales (product / product group reports). */
export type ProductGroupSalesSort = (typeof SORT_VALUES)[number];

/**
 * SQL fragment (needs aliases `p` = payments, `so` = sales_orders): this payment row's share of
 * its order's net (post-refund) amount.
 *
 * An order can be paid with several tenders (split payment). Summing the order total once per
 * payment row would double-count it, so the net amount is divided across the order's tenders in
 * proportion to what each one actually collected (amount_paid - change). For a single-payment
 * order the share is exactly 1, so the result equals the order's net amount, as before.
 */
export const PAYMENT_NET_SHARE_SQL = `(
  (so.final_total_amount - COALESCE((SELECT SUM(r.total_refund_amount) FROM refunds r WHERE r.original_sales_order_id = so.id), 0))
  * CASE
      WHEN COALESCE((SELECT SUM(p2.amount_paid - p2.change) FROM payments p2 WHERE p2.sales_order_id = so.id), 0) = 0
        THEN 1.0 / GREATEST((SELECT COUNT(*) FROM payments p3 WHERE p3.sales_order_id = so.id), 1)
      ELSE (p.amount_paid - p.change)
        / (SELECT SUM(p2.amount_paid - p2.change) FROM payments p2 WHERE p2.sales_order_id = so.id)
    END
)`;
