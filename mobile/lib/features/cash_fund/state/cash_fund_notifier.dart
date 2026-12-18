import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/providers/database_provider.dart';
import '../../../core/services/clock/app_clock.dart';
import '../../auth/state/auth_providers.dart';
import '../../auth/state/auth_state.dart';

/// The signed-in cashier's open cash fund (beginning balance), or null when
/// none has been declared for the current shift yet.
class CashFund {
  const CashFund({required this.id, required this.amount, required this.openedAt});

  final int id;
  final double amount;
  final DateTime openedAt;
}

class CashFundNotifier extends AsyncNotifier<CashFund?> {
  @override
  Future<CashFund?> build() async {
    final auth = ref.watch(authNotifierProvider);
    if (auth is! AuthAuthenticated) return null;
    final db = ref.watch(databaseProvider);
    final row = await db.cashierAccountingDao.getOpenCashFund(auth.user.id);
    if (row == null) return null;
    return CashFund(id: row.id, amount: row.amount, openedAt: row.openedAt);
  }

  /// Declares the starting cash for this shift. [amount] may be 0.
  Future<void> open(double amount) async {
    if (amount < 0) throw ArgumentError.value(amount, 'amount', 'must not be negative');
    final auth = ref.read(authNotifierProvider);
    if (auth is! AuthAuthenticated) throw StateError('Sign in before opening a cash fund.');
    final db = ref.read(databaseProvider);
    await db.cashierAccountingDao.openCashFund(
      cashierId: auth.user.id,
      amount: amount,
      openedAt: ref.read(appClockProvider).now(),
    );
    ref.invalidateSelf();
    await future;
  }

  /// Fixes a mistyped starting cash on the open fund.
  Future<void> correct(double amount) async {
    if (amount < 0) throw ArgumentError.value(amount, 'amount', 'must not be negative');
    final auth = ref.read(authNotifierProvider);
    if (auth is! AuthAuthenticated) throw StateError('Sign in before correcting a cash fund.');
    await ref
        .read(databaseProvider)
        .cashierAccountingDao
        .correctOpenCashFund(cashierId: auth.user.id, amount: amount);
    ref.invalidateSelf();
    await future;
  }
}

final cashFundProvider =
    AsyncNotifierProvider<CashFundNotifier, CashFund?>(CashFundNotifier.new);
