import 'package:dart_mappable/dart_mappable.dart';

part 'cash_fund_status_dto.mapper.dart';

/// Response of `GET /reports/cashier-cash-fund/current` and `POST /reports/cashier-cash-fund`.
@MappableClass()
class CashFundStatusDto with CashFundStatusDtoMappable {
  const CashFundStatusDto({
    required this.isOpen,
    required this.amount,
    this.id,
    this.openedAt,
  });

  final bool isOpen;
  final String? id;
  final double amount;
  final String? openedAt;

  static const fromJson = CashFundStatusDtoMapper.fromJson;
}
