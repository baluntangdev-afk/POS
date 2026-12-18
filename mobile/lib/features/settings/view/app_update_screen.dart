import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/updates/app_update.dart';
import '../../../core/updates/app_update_flow.dart';
import '../../../core/updates/update_server_store.dart';

class AppUpdateScreen extends HookConsumerWidget {
  const AppUpdateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = useMemoized(AppUpdateClient.new);
    const store = UpdateServerStore();
    final controller = useTextEditingController();
    final version = useState<String>('...');
    final status = useState<String?>(null);
    final checking = useState(false);

    useEffect(() {
      client.currentVersionLabel().then((v) => version.value = v);
      store.read().then((v) => controller.text = v);
      return null;
    }, const []);

    Future<void> checkNow() async {
      FocusScope.of(context).unfocus();
      final url = controller.text.trim();
      if (appUpdateManifestUrl(url) == null) {
        status.value = 'Enter the server address first, e.g. https://example.com/api';
        return;
      }
      checking.value = true;
      status.value = null;
      try {
        await store.write(url);
        final offer = await client.check(url);
        if (offer == null) {
          status.value = 'You are on the latest version.';
        } else if (context.mounted) {
          await offerAppUpdate(context, client, offer);
        }
      } catch (_) {
        status.value =
            'Could not reach the update server. Check the address and the connection.';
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
                const Gap(AppSpacing.lg),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Update server',
                    hintText: 'https://example.com/api',
                    helperText:
                        'The app reads <server>/mobile/pos-mobile.json. '
                        'It checks automatically each time it opens.',
                    helperMaxLines: 3,
                    border: OutlineInputBorder(),
                  ),
                ),
                const Gap(AppSpacing.md),
                FilledButton.icon(
                  onPressed: checking.value ? null : checkNow,
                  icon: checking.value
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  label: const Text('Save & check for updates'),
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
        ],
      ),
    );
  }
}
