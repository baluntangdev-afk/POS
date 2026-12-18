import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_store_plus/media_store_plus.dart';

import 'config/environment/app_env.dart';
import 'config/environment/env.dart';
import 'config/environment/orders_server_url.dart';
import 'config/feature_flags.dart';
import 'core/connectivity/connectivity_status_provider.dart';
import 'core/database/app_database.dart';
import 'core/navigation/router.dart';
import 'core/providers/database_provider.dart';
import 'core/seeder/admin_seeder.dart';
import 'core/services/clock/app_clock.dart';
import 'core/services/backup/backup_service.dart';
import 'core/services/backup/backup_storage_service.dart';
import 'core/services/notifications/order_notifications_service.dart';
import 'core/services/transaction_sync/transaction_sync_progress_provider.dart';
import 'core/services/transaction_sync/transaction_sync_service.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/app_update_listener.dart';
import 'core/workers/backup_worker.dart';
import 'core/workers/transaction_sync_worker.dart';
import 'data/backend_api/errors/api_exception.dart';
import 'data/backend_api/sources/transaction_sync_api.dart';
import 'features/auth/state/auth_providers.dart';
import 'features/auth/state/auth_state.dart';
import 'features/auth/state/session_expired_provider.dart';
import 'features/live_orders/entities/order_event.dart';
import 'features/live_orders/entities/orders_feed_state.dart';
import 'features/live_orders/repositories/cartivo_auth_repository.dart';
import 'features/live_orders/repositories/webhook_auth_repository.dart';
import 'features/live_orders/state/cartivo_auth_status_provider.dart';
import 'features/live_orders/state/cartivo_products_sync_provider.dart';
import 'features/live_orders/state/device_token_status_provider.dart';
import 'features/live_orders/state/merchant_device_notifier.dart';
import 'features/live_orders/state/orders_feed_notifier.dart';
import 'features/live_orders/state/webhook_auth_status_provider.dart';
import 'features/ordering/state/ordering_notifier.dart';
import 'features/settings/state/merchant_verification_provider.dart';
import 'features/settings/state/store_info_notifier.dart';
import 'widgets/setup_prompt_dialog.dart';

final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

var _toastPriority = 0;
var _toastUntil = DateTime(0);
final _recentToasts = <String, DateTime>{};

/// The one way to raise an app-wide toast. Routine news never replaces an
/// urgent toast that is still showing, and the same message is not repeated
/// within a few seconds.
void showAppToast(
  String message, {
  Color? color,
  bool urgent = false,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = scaffoldMessengerKey.currentState;
  if (messenger == null) return;
  final now = DateTime.now();
  final priority = urgent ? 2 : 1;
  if (now.isBefore(_toastUntil) && priority < _toastPriority) return;
  final last = _recentToasts[message];
  if (last != null && now.difference(last) < const Duration(seconds: 10)) {
    return;
  }
  _recentToasts[message] = now;
  _toastPriority = priority;
  _toastUntil = now.add(duration);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        duration: duration,
      ),
    );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _boot();
}

Future<void> _boot() async {
  try {
    await _startApp();
  } catch (error, stackTrace) {
    debugPrint('[Startup] failed: $error\n$stackTrace');
    runApp(_StartupFailure(onRetry: _boot));
  }
}

Future<void> _startApp() async {
  await MediaStore.ensureInitialized();
  MediaStore.appFolder = 'POS Backups';

  final db = AppDatabase();
  await AdminSeeder(db).seed();
  final appClock = await AppClock.load();
  final savedOrdersServerUrl = await loadSavedOrdersServerUrl();

  // None of this is needed to draw the first screen, and the notification
  // call waits on a permission dialog, so it must not hold up runApp.
  unawaited(_inBackground(schedulePeriodicBackup));
  unawaited(_inBackground(schedulePeriodicTransactionSync));
  unawaited(_runStartupBackupSafetyNet(db));

  final orderNotifications = OrderNotificationsService();
  unawaited(orderNotifications.initialize());

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        appEnvProvider.overrideWithValue(Env()),
        savedOrdersServerUrlProvider.overrideWithValue(savedOrdersServerUrl),
        orderNotificationsServiceProvider.overrideWithValue(orderNotifications),
        appClockProvider.overrideWithValue(appClock),
      ],
      child: const _App(),
    ),
  );
}

Future<void> _inBackground(Future<void> Function() job) async {
  try {
    await job();
  } catch (error) {
    debugPrint('[Startup] background task failed: $error');
  }
}

class _StartupFailure extends StatelessWidget {
  const _StartupFailure({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 48,
                    color: AppColors.error,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    "The app couldn't start",
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Try again. If it keeps happening, restart the device.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: onRetry,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _runStartupBackupSafetyNet(AppDatabase db) async {
  try {
    final lastBackup = await BackupStorageService.lastBackupAt();
    final isStale =
        lastBackup == null ||
        DateTime.now().difference(lastBackup) > const Duration(hours: 3);
    if (isStale) {
      await BackupService.createBackupIfChanged(db);
    }
  } catch (_) {
    // Best-effort — never block app startup on backup failure.
  }
}

Future<void> _syncTransactionsNow(WidgetRef ref) async {
  await Future.delayed(
    Duration(seconds: Random().nextInt(kTransactionSyncJitterMax.inSeconds)),
  );
  try {
    final storeId = (await ref.read(storeInfoProvider.future))?.storeId ?? '';
    if (storeId.isEmpty) return;
    await TransactionSyncService.syncPending(
      ref.read(databaseProvider),
      ref.read(transactionSyncApiProvider),
      ref.read(webhookAuthRepositoryProvider),
      storeId,
    );
  } catch (_) {
    // Retried on the next scheduled tick or the next reconnect edge.
  }
}

Future<void> _authenticateCartivo(WidgetRef ref) async {
  try {
    final authenticated =
        await ref.read(cartivoAuthRepositoryProvider).authenticate();
    if (authenticated) {
      ref.read(cartivoAuthStatusProvider.notifier).clear();
      unawaited(_fetchCartivoProducts(ref));
    } else {
      _reportCartivoFailure(ref, _cartivoErrorMessage);
    }
  } catch (error) {
    _reportCartivoFailure(ref, _cartivoMessageFrom(error));
  }
}


Future<void> _fetchCartivoProducts(WidgetRef ref) async {
  try {
    final merchantId =
        (await ref.read(storeInfoProvider.future))?.storeId ?? '';
    if (merchantId.isEmpty) return;
    await ref.read(cartivoProductsSyncProvider.notifier).sync(merchantId);
  } catch (error) {
    debugPrint('[Cartivo] fetching products failed: $error');
  }
}

// The dashboard banner is the one surface for this; a toast on top of it
// showed the same message twice.
void _reportCartivoFailure(WidgetRef ref, String message) {
  ref.read(cartivoAuthStatusProvider.notifier).reportFailure(message);
}

const _cartivoErrorMessage =
    'Cartivo service error: authentication failed. Please contact support.';

String _cartivoMessageFrom(Object error) =>
    error is ApiResponseException && error.serverMessage.isNotEmpty
        ? error.serverMessage
        : _cartivoErrorMessage;

Future<void> _drainPendingSync(WidgetRef ref) async {
  try {
    // A sale made offline would otherwise raise a sync attempt that can only
    // fail; the reconnect edge retries it.
    if (!(await ref.read(isOnlineProvider.future))) return;
    final storeId = (await ref.read(storeInfoProvider.future))?.storeId ?? '';
    if (storeId.isEmpty) return;
    final isVerified = await ref.read(merchantVerificationProvider.future);
    if (!isVerified) return;
    await ref
        .read(transactionSyncProgressProvider.notifier)
        .syncAll(
          db: ref.read(databaseProvider),
          api: ref.read(transactionSyncApiProvider),
          auth: ref.read(webhookAuthRepositoryProvider),
          storeId: storeId,
        );
  } catch (_) {
    // Quiet — same as the reconnect trigger; retried on the next scheduled
    // tick, reconnect edge, or manual Sync All.
  }
}

class _App extends ConsumerWidget {
  const _App();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    ref.read(orderNotificationsServiceProvider).onTap = (payload) {
      if (payload == OrderNotificationsService.ordersPayload) {
        router.go('/orders');
      }
    };
    ref.listen(ordersFeedNotifierProvider, (previous, next) {
      _onOrderEvents(previous, next, ref);
    });
    ref.listen(authNotifierProvider, (previous, next) {
      final wasAuthenticated = previous is AuthAuthenticated;
      // The cart now survives leaving New Order, so a sign-out must drop it.
      if (wasAuthenticated && next is! AuthAuthenticated) {
        ref.invalidate(orderingProvider);
      }
      if (!wasAuthenticated && next is AuthAuthenticated) {
        if (!kSkipDeviceRegistration) {
          unawaited(
            ref.read(merchantDeviceNotifierProvider.notifier).refreshStatus(),
          );
        }
        unawaited(_authenticateCartivo(ref));
        unawaited(_drainPendingSync(ref));
      }
    });

    ref.listen(webhookAuthStatusProvider, (previous, next) {
      if (next != null && next != previous) _showAuthToast(next.message);
    });
    ref.listen(deviceTokenStatusProvider, (previous, next) {
      if (next != null && next != previous) _showAuthToast(next.message);
    });
    ref.listen(sessionExpiredProvider, (previous, next) {
      if (!next || previous == true) return;
      if (ref.read(authNotifierProvider) is! AuthAuthenticated) {
        ref.read(sessionExpiredProvider.notifier).clear();
        return;
      }
      final dialogContext =
          router.routerDelegate.navigatorKey.currentState?.overlay?.context;
      if (dialogContext == null) return;
      _showSessionExpiredDialog(dialogContext, ref);
    });
    ref.listen(isOnlineProvider, (previous, next) {
      final wasOnline = previous?.value;
      final isOnline = next.value ?? false;
      if (wasOnline != false || !isOnline) return;
      unawaited(_syncTransactionsNow(ref));
    });
    ref.listen(salesSyncTriggerProvider, (previous, next) {
      if (next.hasValue) unawaited(_drainPendingSync(ref));
    });
    return MaterialApp.router(
      title: 'POS Mobile',
      theme: AppTheme.light,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: scaffoldMessengerKey,
      builder: (context, child) =>
          AppUpdateListener(child: child ?? const SizedBox.shrink()),
    );
  }
}

void _onOrderEvents(
  AsyncValue<OrdersFeedState>? previous,
  AsyncValue<OrdersFeedState> next,
  WidgetRef ref,
) {
  final previousEvents = previous?.value?.events;
  final nextEvents = next.value?.events;
  if (nextEvents == null || nextEvents.isEmpty) return;

  final previousHeadId =
      (previousEvents?.isEmpty ?? true) ? null : previousEvents!.first.eventId;
  final newEvents = <OrderEvent>[];
  for (final event in nextEvents) {
    if (event.eventId == previousHeadId) break;
    newEvents.add(event);
  }

  for (final event in newEvents.reversed) {
    unawaited(_alertOrderEvent(ref, event));
  }
}

// The system notification is the alert. The in-app toast is only the fallback
// when notifications are off, so a new order is never announced twice.
Future<void> _alertOrderEvent(WidgetRef ref, OrderEvent event) async {
  final delivered =
      await ref.read(orderNotificationsServiceProvider).notify(event);
  if (!delivered) _showOrderToast(event);
}

void _showAuthToast(String message) {
  showAppToast(
    message,
    color: AppColors.error,
    urgent: true,
    duration: const Duration(seconds: 5),
  );
}

/// Shown when the session token was rejected and no refresh could recover it.
/// The only action signs the user out, which routes back to `/login`.
void _showSessionExpiredDialog(BuildContext context, WidgetRef ref) {
  unawaited(
    showSetupPromptDialog(
      context,
      type: SetupPromptType.error,
      title: 'Session Expired',
      message: 'Your session has expired. Please sign in again to continue.',
      primaryButtonText: 'Sign In Again',
      barrierDismissible: false,
      onPrimaryPressed: () {
        Navigator.of(context).pop();
        ref.read(sessionExpiredProvider.notifier).clear();
        ref.read(authNotifierProvider.notifier).logout();
      },
    ),
  );
}

void _showOrderToast(OrderEvent event) {
  final data = event.data;
  final (message, color) = switch (event.type) {
    OrderEventType.created => (
      'New order #${data.id} · ${data.items.length} item${data.items.length == 1 ? '' : 's'}',
      AppColors.success,
    ),
    OrderEventType.updated => (
      'Order #${data.id} updated · ${data.status}',
      AppColors.primary,
    ),
    OrderEventType.cancelled => (
      'Order #${data.id} cancelled',
      AppColors.error,
    ),
    OrderEventType.deleted => ('Order #${data.id} removed', AppColors.error),
  };

  showAppToast(message, color: color);
}
