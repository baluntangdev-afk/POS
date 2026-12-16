import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../config/environment/server_address.dart';
import '../../styles/color_set.dart';
import '../../theme/pos_design.dart';

/// Asks for the address of the store's POS backend and saves it on this device.
///
/// Saving closes the app: the address is read once at start-up, so the cashier simply
/// opens the app again to connect to the new server.
Future<void> showServerAddressDialog(
  BuildContext context, {
  required String currentAddress,
  bool dismissible = true,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: dismissible,
    builder: (_) => _ServerAddressDialog(currentAddress: currentAddress, canCancel: dismissible),
  );
}

enum _TestState { idle, testing, ok, failed }

class _ServerAddressDialog extends HookWidget {
  const _ServerAddressDialog({required this.currentAddress, required this.canCancel});

  final String currentAddress;
  final bool canCancel;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController(text: currentAddress);
    final error = useState<String?>(null);
    final testState = useState(_TestState.idle);
    final saving = useState(false);
    useListenable(controller);

    Future<void> test() async {
      final address = normalizeServerAddress(controller.text);
      if (address == null) {
        error.value = 'Enter an address like 192.168.1.10:3100';
        return;
      }
      error.value = null;
      testState.value = _TestState.testing;
      try {
        final response = await Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 4),
            receiveTimeout: const Duration(seconds: 4),
          ),
        ).get<dynamic>('$address/api/v1/health/live');
        testState.value = response.statusCode == 200 ? _TestState.ok : _TestState.failed;
      } catch (_) {
        testState.value = _TestState.failed;
      }
    }

    Future<void> save() async {
      final address = normalizeServerAddress(controller.text);
      if (address == null) {
        error.value = 'Enter an address like 192.168.1.10:3100';
        return;
      }
      saving.value = true;
      await ServerAddressStorage.save(address);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Server saved'),
          content: Text('The app will close. Open it again to connect to\n$address'),
          actions: [
            FilledButton(
              onPressed: () => SystemNavigator.pop(),
              child: const Text('Close app'),
            ),
          ],
        ),
      );
    }

    final statusText = switch (testState.value) {
      _TestState.idle => null,
      _TestState.testing => 'Testing...',
      _TestState.ok => 'Connected to the POS backend.',
      _TestState.failed =>
        'Cannot reach that address. Check the PC is on, on the same Wi-Fi, and the port is allowed.',
    };

    return AlertDialog(
      backgroundColor: ColorSet.light,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.xl)),
      title: const Text('Server address'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the address of the POS backend at this store, e.g. 192.168.1.10:3100',
              style: TextStyle(fontSize: 14, color: POSColors.textSecondary),
            ),
            const SizedBox(height: POSSpacing.md),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              enabled: !saving.value,
              onChanged: (_) {
                testState.value = _TestState.idle;
                error.value = null;
              },
              decoration: InputDecoration(
                labelText: 'Backend address',
                hintText: 'http://192.168.1.10:3100',
                errorText: error.value,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(POSRadius.md)),
              ),
            ),
            if (statusText != null) ...[
              const SizedBox(height: POSSpacing.sm),
              Text(
                statusText,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: switch (testState.value) {
                    _TestState.ok => ColorSet.primary,
                    _TestState.failed => ColorSet.danger,
                    _ => POSColors.textSecondary,
                  },
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (canCancel)
          TextButton(
            onPressed: saving.value ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        TextButton(
          onPressed: saving.value || testState.value == _TestState.testing ? null : test,
          child: const Text('Test'),
        ),
        FilledButton(
          onPressed: saving.value ? null : save,
          style: FilledButton.styleFrom(backgroundColor: ColorSet.primary),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
