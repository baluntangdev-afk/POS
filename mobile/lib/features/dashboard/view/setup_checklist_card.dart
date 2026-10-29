import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_shadows.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../live_orders/state/cartivo_products_sync_provider.dart';
import '../../users/state/users_notifier.dart';

const _kHiddenKey = 'setup_checklist_hidden';

class _Step {
  final String title;
  final String detail;
  final bool done;
  final VoidCallback onTap;

  const _Step({
    required this.title,
    required this.detail,
    required this.done,
    required this.onTap,
  });
}

/// What is left to do on a new device, in one place. It replaces a chain of
/// pop-ups that returned on every visit and offered Sign Out beside the
/// action, and it can be hidden once and for all.
class SetupChecklistCard extends HookConsumerWidget {
  const SetupChecklistCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = useState<bool?>(null);
    useEffect(() {
      SharedPreferences.getInstance().then(
        (p) => hidden.value = p.getBool(_kHiddenKey) ?? false,
      );
      return null;
    }, const []);

    final users = ref.watch(usersProvider).value;
    final productCount = ref.watch(cartivoProductCountProvider).value;
    final syncing = ref.watch(cartivoProductsSyncProvider) != null;

    if (hidden.value != false || users == null || productCount == null) {
      return const SizedBox.shrink();
    }

    final steps = [
      _Step(
        title: 'Store details',
        detail: 'Saved on this device',
        done: true,
        onTap: () => context.push('/settings/store-info'),
      ),
      _Step(
        title: 'Cash payments',
        detail: 'Always on. Add GCash or Maya in Store Information.',
        done: true,
        onTap: () => context.push('/settings/store-info'),
      ),
      _Step(
        title: 'Add an employee',
        detail: 'Give each cashier their own PIN',
        done: users.length > 1,
        onTap: () => context.push('/users'),
      ),
      _Step(
        title: 'Download products',
        detail: syncing ? 'Downloading now…' : 'Needed before you can sell',
        done: productCount > 0,
        onTap: () {
          if (!syncing) {
            ref.read(cartivoProductsSyncProvider.notifier).retry();
          }
        },
      ),
    ];
    final left = steps.where((s) => !s.done).length;
    if (left == 0) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Finish setting up', style: AppTextStyles.headingSm),
                    Text(
                      '${steps.length - left} of ${steps.length} done',
                      style: AppTextStyles.bodySm.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () async {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool(_kHiddenKey, true);
                  hidden.value = true;
                },
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, AppSpacing.touchMin),
                ),
                child: const Text('Hide'),
              ),
            ],
          ),
          const Gap(AppSpacing.xs),
          for (final step in steps) _StepRow(step: step),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final _Step step;

  const _StepRow({required this.step});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: step.onTap,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.sm,
            horizontal: AppSpacing.xs,
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: step.done ? AppColors.success : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: step.done ? AppColors.success : AppColors.primary,
                    width: 2,
                  ),
                ),
                child:
                    step.done
                        ? const Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: Colors.white,
                        )
                        : null,
              ),
              const Gap(AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step.title,
                      style: AppTextStyles.labelLg.copyWith(
                        fontWeight: FontWeight.w600,
                        color:
                            step.done
                                ? AppColors.textSecondary
                                : AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      step.detail,
                      style: AppTextStyles.bodySm.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!step.done)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textDisabled,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
