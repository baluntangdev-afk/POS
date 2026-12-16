import { BadRequestException, NotFoundException } from '@nestjs/common';
import { ConfirmSalesOrderService } from './confirm-sales-order.service';
import { PaymentMethod } from '../../payments/payments.enum';
import { ConfirmSalesOrderDto } from '../dto/confirm-sales-order/confirm-sales-order.dto';
import { PaymentDetailsDto } from '../dto/confirm-sales-order/payment-details.dto';
import { User } from '../../users/entities/user.entity';

function tender(
  method: PaymentMethod,
  amountPaid: string,
  change = '0.00',
): PaymentDetailsDto {
  return {
    payeeName: 'Walk-in',
    method,
    grossAmount: amountPaid,
    taxAmount: '0.00',
    netAmount: amountPaid,
    amountPaid,
    change,
  } as PaymentDetailsDto;
}

describe('ConfirmSalesOrderService', () => {
  const causer = { id: 'user-1' } as unknown as User;
  let saved: unknown[][];
  let findOne: jest.Mock;
  let service: ConfirmSalesOrderService;
  let emit: jest.Mock;

  beforeEach(() => {
    saved = [];
    findOne = jest.fn().mockResolvedValue({ id: 'so-1', finalTotalAmount: '100.00' });
    emit = jest.fn();
    const manager = {
      transaction: jest.fn(async (cb: (m: unknown) => Promise<void>) =>
        cb({
          save: jest.fn(async (entity: unknown) => {
            saved.push(Array.isArray(entity) ? entity : [entity]);
          }),
        }),
      ),
    };
    const repository = {
      create: jest.fn((data: object) => data),
      findOne,
      manager,
    };
    service = new ConfirmSalesOrderService(repository as never, { emit } as never);
  });

  function dto(
    payment: PaymentDetailsDto,
    additional?: PaymentDetailsDto[],
  ): ConfirmSalesOrderDto {
    return {
      payment_details: payment,
      additional_payment_details: additional,
    } as ConfirmSalesOrderDto;
  }

  it('saves a single payment without checking the order total', async () => {
    await service.execute('so-1', dto(tender(PaymentMethod.CASH, '200.00', '100.00')), causer);

    expect(findOne).not.toHaveBeenCalled();
    expect(saved[1]).toHaveLength(1);
    expect(emit).toHaveBeenCalledTimes(1);
  });

  it('saves every tender of a split payment that covers the total', async () => {
    await service.execute(
      'so-1',
      dto(tender(PaymentMethod.CASH, '100.00', '60.00'), [
        tender(PaymentMethod.GCASH, '60.00'),
      ]),
      causer,
    );

    expect(saved[1]).toHaveLength(2);
    expect(emit).toHaveBeenCalledTimes(1);
  });

  it('rejects a split payment that does not cover the total', async () => {
    await expect(
      service.execute(
        'so-1',
        dto(tender(PaymentMethod.CASH, '30.00'), [tender(PaymentMethod.GCASH, '30.00')]),
        causer,
      ),
    ).rejects.toThrow(BadRequestException);
    expect(saved).toHaveLength(0);
    expect(emit).not.toHaveBeenCalled();
  });

  it('rejects a split payment that overpays the total', async () => {
    await expect(
      service.execute(
        'so-1',
        dto(tender(PaymentMethod.CASH, '80.00'), [tender(PaymentMethod.GCASH, '80.00')]),
        causer,
      ),
    ).rejects.toThrow(BadRequestException);
  });

  it('rejects change on a non-cash tender', async () => {
    await expect(
      service.execute(
        'so-1',
        dto(tender(PaymentMethod.CASH, '50.00'), [
          tender(PaymentMethod.GCASH, '60.00', '10.00'),
        ]),
        causer,
      ),
    ).rejects.toThrow('Only a cash payment can give change.');
  });

  it('rejects change larger than the amount paid', async () => {
    await expect(
      service.execute(
        'so-1',
        dto(tender(PaymentMethod.CASH, '10.00', '20.00'), [
          tender(PaymentMethod.GCASH, '90.00'),
        ]),
        causer,
      ),
    ).rejects.toThrow('Change cannot exceed the amount paid.');
  });

  it('rejects a split payment for an unknown order', async () => {
    findOne.mockResolvedValue(null);
    await expect(
      service.execute(
        'so-1',
        dto(tender(PaymentMethod.CASH, '50.00'), [tender(PaymentMethod.GCASH, '50.00')]),
        causer,
      ),
    ).rejects.toThrow(NotFoundException);
  });
});
