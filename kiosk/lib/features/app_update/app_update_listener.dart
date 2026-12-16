import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../styles/color_set.dart';
import 'app_update.dart';

/// Checks the update manifest in the background and offers the update through a
/// dialog. Wraps the whole app, mirroring the wms-mobile updater.
///
/// Checks run shortly after launch and then periodically, but a dialog is only
/// ever shown on the login or menu screens so an update never interrupts a sale.
class AppUpdateListener extends StatefulWidget {
  const AppUpdateListener({
    required this.router,
    required this.manifestUrl,
    required this.child,
    super.key,
    this.checkInterval = const Duration(minutes: 30),
    this.initialDelay = const Duration(seconds: 5),
  });

  final GoRouter router;
  final String manifestUrl;
  final Widget child;
  final Duration checkInterval;
  final Duration initialDelay;

  @override
  State<AppUpdateListener> createState() => _AppUpdateListenerState();
}

class _AppUpdateListenerState extends State<AppUpdateListener> {
  static const _safeLocations = {'/login', '/menu'};

  late final AppUpdateClient _client = AppUpdateClient();
  Timer? _timer;
  bool _busy = false;
  int? _dismissedCode;

  @override
  void initState() {
    super.initState();
    if (_client.platform == null || widget.manifestUrl.trim().isEmpty) return;
    _timer = Timer(widget.initialDelay, _tick);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule(Duration after) {
    _timer?.cancel();
    if (!mounted) return;
    _timer = Timer(after, _tick);
  }

  bool get _onSafeScreen {
    final path = widget.router.routerDelegate.currentConfiguration.uri.path;
    return _safeLocations.contains(path);
  }

  BuildContext? get _dialogContext => widget.router.routerDelegate.navigatorKey.currentContext;

  Future<void> _tick() async {
    if (!mounted) return;
    if (_busy || !_onSafeScreen || _dialogContext == null) {
      // Retry soon: the cashier is mid-sale or the app is still starting.
      _schedule(const Duration(minutes: 2));
      return;
    }
    _busy = true;
    try {
      final offer = await _client.check(widget.manifestUrl);
      if (offer != null && offer.versionCode != _dismissedCode && mounted && _onSafeScreen) {
        await _offer(offer);
      }
    } catch (_) {
      // No manifest / offline. The app keeps working.
    } finally {
      _busy = false;
      _schedule(widget.checkInterval);
    }
  }

  String get _targetName => _client.platform == UpdatePlatform.windows ? 'this computer' : 'this device';

  Future<void> _offer(AppUpdateOffer offer) async {
    final context = _dialogContext;
    if (context == null) return;
    final update = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Update available', style: TextStyle(fontWeight: FontWeight.w700)),
        content: Text(
          'Version ${offer.versionName} is ready. Install it on $_targetName now'
          '${_client.platform == UpdatePlatform.windows ? '. The POS will restart and the backend services will be refreshed, which takes about a minute.' : '.'}'
          '${offer.notes == null ? '' : '\n\n${offer.notes}'}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Later')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Update')),
        ],
      ),
    );
    if (update != true || !mounted) {
      _dismissedCode = offer.versionCode;
      return;
    }
    await _downloadAndInstall(offer);
  }

  Future<void> _downloadAndInstall(AppUpdateOffer offer) async {
    final context = _dialogContext;
    if (context == null) return;
    final navigator = widget.router.routerDelegate.navigatorKey.currentState;
    final progress = ValueNotifier<double?>(null);
    var progressOpen = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('Downloading update', style: TextStyle(fontWeight: FontWeight.w700)),
            content: ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (_, value, __) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(value: value),
                  const SizedBox(height: 12),
                  Text(value == null ? 'Starting' : '${(value * 100).round()}%'),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    void closeProgress() {
      if (progressOpen) {
        progressOpen = false;
        navigator?.pop();
      }
    }

    try {
      final path = await _client.download(
        offer,
        onProgress: (received, total) {
          if (total > 0) progress.value = received / total;
        },
      );
      closeProgress();
      final status = await _client.install(path);
      if (status == InstallStatus.needsPermission) {
        await _info(
          'Allow installs',
          'Turn on "Allow from this source" for this app, then open the app and tap Update again.',
        );
        return;
      }
      if (_client.platform == UpdatePlatform.windows) {
        // The installer closes this app itself; leave first so files are not locked.
        await Future<void>.delayed(const Duration(seconds: 1));
        exit(0);
      }
    } on UpdateChecksumException {
      closeProgress();
      await _info('Update failed', 'The downloaded file was damaged. Please try again.');
    } catch (_) {
      closeProgress();
      await _info(
        'Update failed',
        'The update could not be downloaded or started. Try again when the network is available.',
      );
    } finally {
      progress.dispose();
    }
  }

  Future<void> _info(String title, String message) async {
    final context = _dialogContext;
    if (context == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: FilledButton.styleFrom(backgroundColor: ColorSet.primary),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
