import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/backend_api/errors/api_exception.dart';
import 'package:mobile/features/live_orders/use_cases/cartivo_pos_error.dart';

void main() {
  test('merchant_not_found is its own, non-retryable error with a clear message', () {
    final failure = cartivoPosFailureFrom(
      ApiResponseException(
        statusCode: 404,
        code: 'merchant_not_found',
        serverMessage: 'No such merchant for this client.',
      ),
    );
    expect(failure.error, CartivoPosError.merchantNotFound);
    expect(failure.error.isRetryable, isFalse);
    expect(failure.message, contains('isn\'t available to this POS account'));
    expect(failure.message, contains('Store Information'));
  });

  test('a 404 for an unknown order is still an order error', () {
    final failure = cartivoPosFailureFrom(
      ApiResponseException(statusCode: 404, code: 'order_not_found'),
    );
    expect(failure.error, CartivoPosError.orderNotFound);
  });
}
