import 'package:dart_mappable/dart_mappable.dart';

import '../enums/sales_order_type.dart';
import 'payment_details_dto.dart';

part 'confirm_sales_order_dto.mapper.dart';

@MappableClass()
class ConfirmSalesOrderDto with ConfirmSalesOrderDtoMappable {
  const ConfirmSalesOrderDto({
    required this.paymentDetails,
    required this.soType,
    this.additionalPaymentDetails,
  });

  @MappableField(key: 'payment_details')
  final PaymentDetailsDto paymentDetails;

  /// Further tenders when the order is split-paid (omitted for a single payment, so
  /// the request stays identical to what older backends accept).
  @MappableField(key: 'additional_payment_details')
  final List<PaymentDetailsDto>? additionalPaymentDetails;

  final SalesOrderType soType;

  static const fromJson = ConfirmSalesOrderDtoMapper.fromJson;
}
