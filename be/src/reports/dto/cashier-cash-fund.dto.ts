import { ApiProperty } from '@nestjs/swagger';
import { IsNumber, Max, Min } from 'class-validator';

export class OpenCashFundDto {
  @ApiProperty({
    description: 'Cash in the drawer before the shift starts (the cash fund). 0 is allowed.',
    example: 2000,
  })
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(10_000_000)
  amount: number;
}

export class CashFundStatusDto {
  @ApiProperty({ description: 'Whether the cashier has an open cash fund', example: true })
  isOpen: boolean;

  @ApiProperty({
    description: 'Cash fund id; null when none is open',
    nullable: true,
    example: '0198f2b1-7c3a-7c3a-8b1a-2f6e9c1d4a10',
  })
  id: string | null;

  @ApiProperty({ description: 'Declared starting cash (0 when none is open)', example: 2000 })
  amount: number;

  @ApiProperty({
    description: 'When the fund was declared (ISO 8601); null when none is open',
    nullable: true,
    example: '2026-07-10T20:15:00.000Z',
  })
  openedAt: string | null;
}
