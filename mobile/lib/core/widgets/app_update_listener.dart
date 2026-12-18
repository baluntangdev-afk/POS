import 'package:flutter/material.dart';

import '../navigation/navigator_key.dart';
import '../updates/app_update.dart';
import '../updates/app_update_flow.dart';
import '../updates/update_config.dart';

/// Checks the update server once when the app opens and offers a newer
/// release. Silent when the device is offline or the version file does not
/// exist yet.
class AppUpdateListener extends StatefulWidget {
  const AppUpdateListener({required this.child, super.key});

  final Widget child;

  @override
  State<AppUpdateListener> createState() => _AppUpdateListenerState();
}

class _AppUpdateListenerState extends State<AppUpdateListener> {
  final _client = AppUpdateClient();
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    if (_checked || !mounted) return;
    _checked = true;
    try {
      final offer = await _client.check(kUpdateManifestUrl);
      if (!mounted || offer == null) return;
      final navContext = appNavigatorKey.currentContext;
      if (navContext == null || !navContext.mounted) return;
      await offerAppUpdate(navContext, _client, offer);
    } catch (_) {
      // Offline or no version file yet. The app keeps working.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
