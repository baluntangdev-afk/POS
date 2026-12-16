import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../data/backend_api/schemas/cash_fund_status_dto.dart';
import '../../../data/backend_api/sources/reports_api.dart';

/// The logged-in cashier's cash fund (beginning balance) for the current shift.
///
/// Auto-disposed so it is re-read every time the menu is shown: closing the Daily
/// Report ends the shift on the backend, and the next visit prompts for a new fund.
final cashFundProvider =
    AsyncNotifierProvider.autoDispose<CashFundNotifier, CashFundStatusDto>(
  CashFundNotifier.new,
  name: 'cashFundProvider',
);

class CashFundNotifier extends AsyncNotifier<CashFundStatusDto> {
  @override
  Future<CashFundStatusDto> build() {
    return ref.watch(reportsApiProvider).getCashierCashFund();
  }

  /// Declares the starting cash. Throws on failure so the dialog can show the error.
  Future<void> open(double amount) async {
    final status = await ref.read(reportsApiProvider).openCashierCashFund(amount);
    state = AsyncData(status);
  }
}
