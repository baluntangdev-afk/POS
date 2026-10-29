import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/providers/database_provider.dart';
import '../../../core/services/clock/app_clock.dart';
import '../../auth/state/auth_providers.dart';
import '../../auth/state/auth_state.dart';

/// Where today's closing stands. [zDone] is null for cashiers, who never see
/// the store-wide Z-Reading step.
class EndOfDayStatus {
  const EndOfDayStatus({
    required this.unsyncedSales,
    required this.xDone,
    required this.dailyDone,
    required this.zDone,
  });

  final int unsyncedSales;
  final bool xDone;
  final bool dailyDone;
  final bool? zDone;
}

final endOfDayProvider = FutureProvider.autoDispose<EndOfDayStatus>((ref) async {
  final auth = ref.watch(authNotifierProvider);
  if (auth is! AuthAuthenticated) throw StateError('Sign in first');
  final db = ref.watch(databaseProvider);
  final now = ref.watch(appClockProvider).now();

  bool isToday(DateTime t) {
    final l = t.toLocal();
    return l.year == now.year && l.month == now.month && l.day == now.day;
  }

  final storeId = (await db.storeInfoDao.getStoreInfo())?.storeId ?? '';
  final unsynced =
      storeId.isEmpty ? 0 : await db.salesDao.getUnsyncedSaleCount(storeId: storeId);

  final dao = db.cashierAccountingDao;
  final x = await dao.getXReadingHistory(
    limit: 1,
    offset: 0,
    cashierId: auth.user.id,
  );
  final daily = await dao.getDailyReportHistory(
    limit: 1,
    offset: 0,
    cashierId: auth.user.id,
  );
  bool? zDone;
  if (auth.user.isAdminOrSupervisor) {
    final z = await dao.getZReadingHistory(limit: 1, offset: 0);
    zDone = z.isNotEmpty && isToday(z.first.generatedAt);
  }

  return EndOfDayStatus(
    unsyncedSales: unsynced,
    xDone: x.isNotEmpty && isToday(x.first.generatedAt),
    dailyDone: daily.isNotEmpty && isToday(daily.first.generatedAt),
    zDone: zDone,
  );
});
