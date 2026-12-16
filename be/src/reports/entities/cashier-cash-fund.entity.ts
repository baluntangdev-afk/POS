import { Entity, Column, ManyToOne, JoinColumn, CreateDateColumn, UpdateDateColumn } from 'typeorm';
import { UuidIdEntity } from '../../utils/uuid-id.entity';
import { User } from '../../users/entities/user.entity';

/**
 * Cash a cashier declares in their drawer before starting to sell. Open while `closedAt` is null;
 * closed when the cashier closes their Daily Report.
 */
@Entity('cashier_cash_funds')
export class CashierCashFund extends UuidIdEntity {
  @ManyToOne(() => User, { nullable: false })
  @JoinColumn({ name: 'cashier_id' })
  cashier: User;

  /** numeric(14,2) — returned by pg as a string. */
  @Column({ type: 'numeric', precision: 14, scale: 2, name: 'amount' })
  amount: string;

  @Column({ type: 'timestamp', name: 'opened_at', default: () => 'CURRENT_TIMESTAMP' })
  openedAt: Date;

  @Column({ type: 'timestamp', name: 'closed_at', nullable: true })
  closedAt: Date | null;

  @Column({ type: 'uuid', name: 'daily_report_id', nullable: true })
  dailyReportId: string | null;

  @CreateDateColumn({ type: 'timestamp', name: 'created_at' })
  createdAt: Date;

  @UpdateDateColumn({ type: 'timestamp', name: 'updated_at' })
  updatedAt: Date;
}
