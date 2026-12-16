import { ConflictException, Injectable } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { EntityManager, IsNull, Repository } from 'typeorm';
import { User } from '../../users/entities/user.entity';
import { toDecimalNumber } from '../../utils/calculation.helper';
import { CashierCashFund } from '../entities/cashier-cash-fund.entity';
import { CashFundStatusDto, OpenCashFundDto } from '../dto/cashier-cash-fund.dto';

/**
 * Cashier cash fund (beginning balance): the starting cash a cashier declares before a shift.
 * It stays open until the cashier closes their Daily Report.
 */
@Injectable()
export class CashierCashFundService {
  constructor(
    @InjectRepository(CashierCashFund)
    private readonly cashFundRepository: Repository<CashierCashFund>,
  ) {}

  async getStatus(causer: User): Promise<CashFundStatusDto> {
    return toStatusDto(await this.findOpen(causer.id, this.cashFundRepository.manager));
  }

  async open(causer: User, dto: OpenCashFundDto): Promise<CashFundStatusDto> {
    const existing = await this.findOpen(causer.id, this.cashFundRepository.manager);
    if (existing != null) {
      throw new ConflictException(
        'A cash fund is already open for this cashier. Close the Daily Report to start a new one.',
      );
    }

    try {
      const saved = await this.cashFundRepository.save(
        this.cashFundRepository.create({
          cashier: { id: causer.id } as User,
          amount: dto.amount.toFixed(2),
          openedAt: new Date(),
          closedAt: null,
          dailyReportId: null,
        }),
      );
      return toStatusDto(saved);
    } catch (error) {
      // Lost a race with a concurrent request: the partial unique index rejected the second row.
      if ((error as { code?: string }).code === '23505') {
        throw new ConflictException('A cash fund is already open for this cashier.');
      }
      throw error;
    }
  }

  /** The cashier's currently open fund, or null. Works inside a caller's transaction. */
  findOpen(userId: number, manager: EntityManager): Promise<CashierCashFund | null> {
    return manager.getRepository(CashierCashFund).findOne({
      where: { cashier: { id: userId }, closedAt: IsNull() },
    });
  }

  /** Ends the cashier's shift fund when their Daily Report closes. */
  async closeForDailyReport(
    userId: number,
    dailyReportId: string,
    closedAt: Date,
    manager: EntityManager,
  ): Promise<void> {
    await manager.query(
      `UPDATE cashier_cash_funds
       SET closed_at = $1, daily_report_id = $2, updated_at = now()
       WHERE cashier_id = $3 AND closed_at IS NULL`,
      [closedAt, dailyReportId, userId],
    );
  }
}

function toStatusDto(fund: CashierCashFund | null): CashFundStatusDto {
  if (fund == null) {
    return { isOpen: false, id: null, amount: 0, openedAt: null };
  }
  return {
    isOpen: true,
    id: fund.id,
    amount: toDecimalNumber(fund.amount),
    openedAt: fund.openedAt.toISOString(),
  };
}
