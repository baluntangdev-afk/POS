import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { ArrayMaxSize, IsArray, IsEnum, IsOptional, ValidateNested } from 'class-validator';
import { Type } from 'class-transformer';
import { SalesOrderType } from '../../sales-orders.enum';
import { PaymentDetailsDto } from './payment-details.dto';

/**
 * DTO for confirming a sales order (payment and status).
 */
export class ConfirmSalesOrderDto {
  @ApiProperty({
    type: () => PaymentDetailsDto,
    description: 'Payment details (payee, method, amounts, change)',
  })
  @ValidateNested()
  @Type(() => PaymentDetailsDto)
  payment_details: PaymentDetailsDto;

  @ApiPropertyOptional({
    type: () => PaymentDetailsDto,
    isArray: true,
    description:
      'Further tenders when the order is split-paid. Together with payment_details they must ' +
      'add up (amountPaid - change) to the order total.',
  })
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(10)
  @ValidateNested({ each: true })
  @Type(() => PaymentDetailsDto)
  additional_payment_details?: PaymentDetailsDto[];

  @ApiProperty({
    description: 'Sales order type',
    enum: SalesOrderType,
    example: 'Dine-In',
  })
  @IsEnum(SalesOrderType)
  soType: SalesOrderType;
}
