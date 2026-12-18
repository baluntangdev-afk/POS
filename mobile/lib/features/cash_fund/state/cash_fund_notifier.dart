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
    ref.invalidate(openCashDrawersProvider);
    await future;
  }

  /// Fixes a mistyped starting cash on an open fund — the signed-in cashier's
  /// own, or [cashierId]'s when a supervisor edits another cashier's drawer.
  Future<void> correct(double amount, {int? cashierId}) async {
    if (amount < 0) throw ArgumentError.value(amount, 'amount', 'must not be negative');
    final auth = ref.read(authNotifierProvider);
    if (auth is! AuthAuthenticated) throw StateError('Sign in before correcting a cash fund.');
    await ref
        .read(databaseProvider)
        .cashierAccountingDao
        .correctOpenCashFund(cashierId: cashierId ?? auth.user.id, amount: amount);
    ref.invalidateSelf();
    ref.invalidate(openCashDrawersProvider);
    await future;
  }
}

final cashFundProvider =
    AsyncNotifierProvider<CashFundNotifier, CashFund?>(CashFundNotifier.new);

/// An open cash fund with the cash taken since it opened.
class CashDrawer {
  const CashDrawer({
    required this.cashierId,
    required this.cashierName,
    required this.startingCash,
    required this.openedAt,
    required this.cashSales,
    required this.cashRefunds,
  });

  final int cashierId;
  final String cashierName;
  final double startingCash;
  final DateTime openedAt;
  final double cashSales;
  final double cashRefunds;

  double get expectedCash => startingCash + cashSales - cashRefunds;
}

/// Open drawers the signed-in user may see: every cashier's for admins and
/// supervisors, only their own for cashiers. Recomputed each time it is watched
/// afresh so the cash figures are current.
final openCashDrawersProvider = FutureProvider.autoDispose<List<CashDrawer>>((ref) async {
  final auth = ref.watch(authNotifierProvider);
  if (auth is! AuthAuthenticated) return const [];
  final db = ref.watch(databaseProvider);
  final now = ref.read(appClockProvider).now();
  final storeInfo = await db.storeInfoDao.getStoreInfo();
  final storeId = (storeInfo?.storeId.isNotEmpty ?? false) ? storeInfo!.storeId : null;

  final funds = await db.cashierAccountingDao.getOpenCashFunds();
  final visible = auth.user.isAdminOrSupervisor
      ? funds
      : funds.where((f) => f.fund.cashierId == auth.user.id);

  return [
    for (final f in visible)
      await () async {
        final cash = await db.salesDao.getShiftCashForCashier(
          f.fund.openedAt,
          now,
          f.fund.cashierId,
          storeId: storeId,
        );
        return CashDrawer(
          cashierId: f.fund.cashierId,
          cashierName: f.cashierName,
          startingCash: f.fund.amount,
          openedAt: f.fund.openedAt,
          cashSales: cash.cashSales,
          cashRefunds: cash.cashRefunds,
        );
      }(),
  ];
});
