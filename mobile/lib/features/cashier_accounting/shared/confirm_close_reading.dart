import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';

/// Says what closing a reading will do before it is done: how many sales and
/// how much it covers, and that those sales can no longer be voided.
Future<bool> confirmCloseReading(
  BuildContext context, {
  required String reading,
  required int transactionCount,
  required double total,
  required bool storeWide,
  required String confirmLabel,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          title: Text('Close $reading?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$transactionCount '
                '${transactionCount == 1 ? 'transaction' : 'transactions'}',
                style: AppTextStyles.bodyMd.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                'PHP ${total.toStringAsFixed(2)}',
                style: AppTextStyles.displayMd.copyWith(
                  color: AppColors.primary,
                ),
              ),
              const Gap(AppSpacing.md),
              Text(
                storeWide
                    ? 'This closes the day for every cashier. These sales can '
                        'no longer be voided, and a new period starts.'
                    : 'These sales can no longer be voided, and a new period '
                        'starts.',
                style: AppTextStyles.bodyMd,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Not yet'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        ),
  );
  return ok == true;
}
