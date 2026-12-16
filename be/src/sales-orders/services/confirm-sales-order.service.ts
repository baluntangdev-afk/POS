import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { SalesOrder } from '../entities/sales-order.entity';
import { Repository } from 'typeorm';
import { InjectRepository } from '@nestjs/typeorm';
import { ConfirmSalesOrderDto } from '../dto/confirm-sales-order/confirm-sales-order.dto';
import { PaymentDetailsDto } from '../dto/confirm-sales-order/payment-details.dto';
import { User } from '../../users/entities/user.entity';
import { PaymentDetailsToPaymentMapper } from '../../payments/mapper/payment-details-to-payment.mapper';
import { PaymentMethod } from '../../payments/payments.enum';
import { SalesOrderStatus } from '../sales-orders.enum';
import { EventEmitter2 } from '@nestjs/event-emitter';
import { SalesOrderEvents } from '../events';
import { OrderConfirmedEvent } from '../events/order-confirmed.event';

/** Rounding tolerance (in currency units) when comparing tendered amounts to the order total. */
const SPLIT_PAYMENT_TOLERANCE = 0.01;

@Injectable()
export class ConfirmSalesOrderService {
  constructor(
    @InjectRepository(SalesOrder)
    private readonly salesOrderRepository: Repository<SalesOrder>,
    private readonly eventEmitter: EventEmitter2,
  ) {}

  async execute(soId: string, confirmSalesOrderDto: ConfirmSalesOrderDto, causer: User) {
    const additional = confirmSalesOrderDto.additional_payment_details ?? [];
    const tenders = [confirmSalesOrderDto.payment_details, ...additional];

    // Split payment: the tenders together must cover the order total exactly.
    if (additional.length > 0) {
      await this.assertSplitPaymentsCoverTotal(soId, tenders);
    }

    const salesOrder = this.salesOrderRepository.create({
      id: soId,
      status: SalesOrderStatus.CONFIRMED,
      updatedBy: causer,
    });

    const payments = tenders.map((tender) =>
      PaymentDetailsToPaymentMapper.toEntity(soId, tender),
    );

    await this.salesOrderRepository.manager.transaction(async (transactionalEntityManager) => {
      await transactionalEntityManager.save(salesOrder);
      await transactionalEntityManager.save(payments);
    });

    this.eventEmitter.emit(SalesOrderEvents.ORDER_CONFIRMED, new OrderConfirmedEvent(soId, causer));

    return soId;
  }

  private async assertSplitPaymentsCoverTotal(
    soId: string,
    tenders: PaymentDetailsDto[],
  ): Promise<void> {
    const order = await this.salesOrderRepository.findOne({
      where: { id: soId },
      select: { id: true, finalTotalAmount: true },
    });
    if (order == null) {
      throw new NotFoundException(`Sales order ${soId} not found.`);
    }

    let collected = 0;
    for (const tender of tenders) {
      const paid = Number.parseFloat(tender.amountPaid);
      const change = Number.parseFloat(tender.change);
      if (!Number.isFinite(paid) || !Number.isFinite(change) || paid < 0 || change < 0) {
        throw new BadRequestException('Payment amounts must be valid, non-negative numbers.');
      }
      if (change > paid) {
        throw new BadRequestException('Change cannot exceed the amount paid.');
      }
      if (change > 0 && tender.method !== PaymentMethod.CASH) {
        throw new BadRequestException('Only a cash payment can give change.');
      }
      collected += paid - change;
    }

    const total = Number.parseFloat(order.finalTotalAmount);
    if (Math.abs(collected - total) > SPLIT_PAYMENT_TOLERANCE) {
      throw new BadRequestException(
        `Split payments total ${collected.toFixed(2)} but the order total is ${total.toFixed(2)}.`,
      );
    }
  }
}
