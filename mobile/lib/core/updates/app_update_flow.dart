import 'package:flutter/material.dart';

import 'app_update.dart';

/// Asks the user to install [offer]; on "Update" downloads and installs it.
/// Returns true if the install screen was opened.
Future<bool> offerAppUpdate(
  BuildContext context,
  AppUpdateClient client,
  AppUpdateOffer offer,
) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Update available'),
      content: Text(
        'Version ${offer.versionName} is ready.'
        '${offer.notes == null ? '' : '\n\n${offer.notes}'}'
        '\n\nIt installs over this app and keeps your data.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Later'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Update'),
        ),
      ],
    ),
  );
  if (accepted != true || !context.mounted) return false;
  if (!await client.canInstall()) {
    if (!context.mounted) return false;
    // Ask before downloading ~70 MB that Android would then refuse to install.
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Allow app updates'),
        content: const Text(
          'Android needs your permission before POS Mobile can install updates.\n\n'
          'Tap "Open settings", switch on "Allow from this source", then come '
          'back and check for updates again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (openSettings == true) await client.openInstallSettings();
    return false;
  }
  if (!context.mounted) return false;
  return downloadAndInstall(context, client, offer);
}

Future<bool> downloadAndInstall(
  BuildContext context,
  AppUpdateClient client,
  AppUpdateOffer offer,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final progress = ValueNotifier<double?>(null);
  var progressOpen = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Downloading update'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (context, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: value),
              const SizedBox(height: 8),
              Text(value == null ? 'Starting' : '${(value * 100).round()}%'),
            ],
          ),
        ),
      ),
    ),
  );

  void closeProgress() {
    if (!progressOpen) return;
    progressOpen = false;
    navigator.pop();
  }

  var downloaded = false;
  try {
    final path = await client.download(
      offer,
      onProgress: (received, total) {
        if (total > 0) progress.value = received / total;
      },
    );
    downloaded = true;
    closeProgress();
    // Android opens its "install unknown apps" settings when the permission is
    // missing; once the user allows it they come back here and retry with the
    // file already downloaded.
    while (await client.install(path) == InstallStatus.needsPermission) {
      if (!context.mounted) return false;
      final retry = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Allow installs'),
          content: const Text(
            'Turn on "Allow from this source" for POS Mobile, come back, '
            'and tap Install.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Install'),
            ),
          ],
        ),
      );
      if (retry != true) return false;
    }
    return true;
  } catch (error) {
    closeProgress();
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Update failed'),
          content: Text(
            error is UpdateChecksumException
                ? 'The downloaded file did not match the published checksum. '
                    'Nothing was installed.'
                : downloaded
                    ? 'The installer could not be opened. Try again from '
                        'Settings > App Updates.'
                    : 'The update could not be downloaded. Try again when the '
                        'network is available.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
    return false;
  } finally {
    progress.dispose();
  }
}