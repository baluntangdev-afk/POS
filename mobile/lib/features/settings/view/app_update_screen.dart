import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/updates/app_update.dart';
import '../../../core/updates/app_update_flow.dart';
import '../../../core/updates/update_config.dart';

class AppUpdateScreen extends HookConsumerWidget {
  const AppUpdateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = useMemoized(AppUpdateClient.new);
    final version = useState<String>('...');
    final status = useState<String?>(null);
    final checking = useState(false);

    final canInstall = useState<bool?>(null);

    Future<void> refreshPermission() async {
      try {
        canInstall.value = await client.canInstall();
      } catch (_) {
        canInstall.value = true; // e.g. not on Android: nothing to ask for
      }
    }

    useEffect(() {
      client.currentVersionLabel().then((v) => version.value = v);
      refreshPermission();
      return null;
    }, const []);

    // The user toggles the permission in Android settings, then comes back.
    useOnAppLifecycleStateChange((previous, current) {
      if (current == AppLifecycleState.resumed) refreshPermission();
    });

    Future<void> checkNow() async {
      if (appUpdateManifestUrl(kUpdateManifestUrl) == null) {
        status.value = 'Update checking is turned off in this build.';
        return;
      }
      checking.value = true;
      status.value = null;
      try {
        final offer = await client.check(kUpdateManifestUrl);
        if (offer == null) {
          status.value = 'You are on the latest version.';
        } else if (context.mounted) {
          await offerAppUpdate(context, client, offer);
        }
      } catch (_) {
        status.value =
            'Could not reach the update server. Check the connection and try again.';
      } finally {
        checking.value = false;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('App Updates')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Installed version', style: AppTextStyles.labelMd),
                const Gap(4),
                Text(version.value, style: AppTextStyles.headingSm),
                const Gap(AppSpacing.sm),
                Text(
                  'The app checks for a new version automatically each time '
                  'it opens.',
                  style: AppTextStyles.bodyMd.copyWith(color: AppColors.textSecondary),
                ),
                const Gap(AppSpacing.lg),
                FilledButton.icon(
                  onPressed: checking.value ? null : checkNow,
                  icon: checking.value
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  label: const Text('Check for updates'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, AppSpacing.touchPreferred),
                  ),
                ),
                if (status.value != null) ...[
                  const Gap(AppSpacing.md),
                  Text(
                    status.value!,
                    style: AppTextStyles.bodyMd.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          const Gap(AppSpacing.lg),
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Install permission', style: AppTextStyles.labelMd),
                const Gap(4),
                Row(
                  children: [
                    Icon(
                      canInstall.value == false
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_rounded,
                      color: canInstall.value == false
                          ? AppColors.textSecondary
                          : Colors.green.shade700,
                    ),
                    const Gap(AppSpacing.sm),
                    Expanded(
                      child: Text(
                        canInstall.value == false
                            ? 'Not allowed yet'
                            : 'Allowed - updates can be installed',
                        style: AppTextStyles.headingSm,
                      ),
                    ),
                  ],
                ),
                const Gap(AppSpacing.sm),
                Text(
                  'Android asks you to allow POS Mobile to install updates '
                  'once. Turn on "Allow from this source" in its settings.',
                  style: AppTextStyles.bodyMd.copyWith(color: AppColors.textSecondary),
                ),
                if (canInstall.value == false) ...[
                  const Gap(AppSpacing.lg),
                  OutlinedButton.icon(
                    onPressed: client.openInstallSettings,
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Open Android settings'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, AppSpacing.touchPreferred),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
