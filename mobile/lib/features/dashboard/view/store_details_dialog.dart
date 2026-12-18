import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../widgets/payment_methods_card.dart';
import '../../../widgets/section_card.dart';
import '../../settings/state/store_info_notifier.dart';
import '../../settings/view/merchant_name_lookup.dart';
import '../../settings/view/store_info_screen.dart'
    show
        generateStoreId,
        maybeOfferDataTransfer,
        shouldOfferDataTransfer,
        storeSaveErrorMessage;

Future<void> showStoreDetailsDialog(
  BuildContext context, {
  required VoidCallback onSignOut,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    // Setup is required (Sign Out is the way out); letting Back close it would
    // reopen it empty and throw away what was typed.
    builder: (_) => PopScope(
      canPop: false,
      child: StoreDetailsDialog(onSignOut: onSignOut),
    ),
  );
}

class StoreDetailsDialog extends HookConsumerWidget {
  const StoreDetailsDialog({super.key, required this.onSignOut});

  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.read(storeInfoProvider).value;

    final formKey = useMemoized(GlobalKey<FormState>.new);
    final storeIdCtrl = useTextEditingController(text: info?.storeId ?? '');
    final nameCtrl = useTextEditingController(text: info?.storeName ?? '');
    final addressCtrl = useTextEditingController(text: info?.address ?? '');
    final tinCtrl = useTextEditingController(text: info?.tin ?? '');
    final terminalNameCtrl = useTextEditingController(
      text: info?.terminalName ?? '',
    );
    final lookup = useMerchantNameLookup(
      ref,
      storeIdCtrl: storeIdCtrl,
      nameCtrl: nameCtrl,
      terminalNameCtrl: terminalNameCtrl,
    );
    final isSubmitting = useState(false);
    final errorMessage = useState<String?>(null);

    Future<void> onSave() async {
      if (!(formKey.currentState?.validate() ?? false)) return;
      isSubmitting.value = true;
      errorMessage.value = null;
      final offerDataTransfer = await shouldOfferDataTransfer(
        ref,
        previousStoreId: info?.storeId ?? '',
        newStoreId: storeIdCtrl.text.trim(),
      );
      try {
        final verifiedOnline = await ref
            .read(storeInfoProvider.notifier)
            .save(
              storeId: storeIdCtrl.text.trim(),
              storeName: nameCtrl.text.trim(),
              address: addressCtrl.text.trim(),
              tin: tinCtrl.text.trim(),
              terminalName: terminalNameCtrl.text.trim(),
              taxRate: info?.taxRate ?? 0.0,
              currency: info?.currency ?? 'PHP',
              receiptFooter: info?.receiptFooter ?? '',
              // A new store with no connection yet must not be stuck here.
              allowOfflineSetup: true,
            );
        // Show the transfer offer, if any, while this dialog is still on
        // screen — popping first would leave `context` unmounted before
        // maybeOfferDataTransfer could use it.
        if (offerDataTransfer && context.mounted) {
          await maybeOfferDataTransfer(context, ref);
        }
        if (!context.mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        Navigator.of(context, rootNavigator: true).pop();
        if (!verifiedOnline) {
          messenger
            ..clearSnackBars()
            ..showSnackBar(
              const SnackBar(
                content: Text(
                  "Saved on this device. Couldn't reach the server to verify "
                  'the store ID, so finish setup once you are back online.',
                ),
                duration: Duration(seconds: 6),
              ),
            );
        }
      } catch (e) {
        errorMessage.value = storeSaveErrorMessage(e);
        isSubmitting.value = false;
      }
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        width: 480,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow.withValues(alpha: 0.2),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Set Up Store', style: AppTextStyles.headingLg),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Set up your store details before operating the system.',
                    style: AppTextStyles.bodySm.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  SectionCard(
                    title: 'Basic Info',
                    children: [
                      TextFormField(
                        controller: storeIdCtrl,
                        decoration: InputDecoration(
                          labelText: 'Store ID',
                          hintText: 'From your Cartivo account',
                          helperText: storeIdHelperText(
                            lookup.value,
                            'Use the Store ID shown in your Cartivo account.',
                          ),
                          helperMaxLines: 2,
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.refresh),
                            tooltip: 'Generate an ID (only without a Cartivo account)',
                            onPressed:
                                () => storeIdCtrl.text = generateStoreId(),
                          ),
                        ),
                        textCapitalization: TextCapitalization.characters,
                        validator:
                            (v) =>
                                (v?.trim().isEmpty ?? true)
                                    ? 'Store ID is required'
                                    : null,
                      ),
                      const Gap(AppSpacing.md),
                      TextFormField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Store Name',
                          helperText:
                              'Your Cartivo account may replace this name.',
                          border: OutlineInputBorder(),
                        ),
                        textCapitalization: TextCapitalization.words,
                        validator:
                            (v) =>
                                (v?.trim().isEmpty ?? true)
                                    ? 'Store name is required'
                                    : null,
                      ),
                      const Gap(AppSpacing.md),
                      TextFormField(
                        controller: addressCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Address',
                          border: OutlineInputBorder(),
                        ),
                        maxLines: 2,
                        validator:
                            (v) =>
                                (v?.trim().isEmpty ?? true)
                                    ? 'Address is required'
                                    : null,
                      ),
                      const Gap(AppSpacing.md),
                      TextFormField(
                        controller: tinCtrl,
                        decoration: const InputDecoration(
                          labelText: 'TIN',
                          hintText: '000-000-000-000',
                          border: OutlineInputBorder(),
                        ),
                        validator:
                            (v) =>
                                (v?.trim().isEmpty ?? true)
                                    ? 'TIN is required'
                                    : null,
                      ),
                      const Gap(AppSpacing.md),
                      TextFormField(
                        controller: terminalNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Terminal Name',
                          hintText: 'e.g. Front Counter, Terminal 1',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const PaymentMethodsCard(),
                  if (errorMessage.value != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.errorLight,
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusMd,
                        ),
                      ),
                      child: Text(
                        errorMessage.value!,
                        style: AppTextStyles.bodySm.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed:
                              isSubmitting.value
                                  ? null
                                  : () {
                                    Navigator.of(
                                      context,
                                      rootNavigator: true,
                                    ).pop();
                                    onSignOut();
                                  },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.error,
                            side: BorderSide(
                              color: AppColors.error.withValues(alpha: 0.5),
                            ),
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.md,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusMd,
                              ),
                            ),
                          ),
                          child: const Text('Sign Out'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          onPressed: isSubmitting.value ? null : onSave,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.md,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusMd,
                              ),
                            ),
                          ),
                          child:
                              isSubmitting.value
                                  ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                  : const Text(
                                    'Save',
                                    style: TextStyle(color: Colors.white),
                                  ),
                        ),
                      ),
                    ],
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
