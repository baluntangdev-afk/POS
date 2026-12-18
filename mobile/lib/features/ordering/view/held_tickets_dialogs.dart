import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../entities/held_ticket.dart';
import '../state/held_tickets_notifier.dart';
import '../state/ordering_notifier.dart';

/// Parks the current order and clears the cart. Asks for an optional name.
Future<void> saveCurrentTicket(BuildContext context, WidgetRef ref) async {
  final sale = ref.read(orderingProvider).value?.sale;
  if (sale == null || sale.items.isEmpty) return;

  final name = await showDialog<String>(
    context: context,
    builder: (_) => const _SaveTicketDialog(),
  );
  if (name == null) return;

  try {
    await ref.read(heldTicketsProvider.notifier).save(sale, name: name);
    ref.read(orderingProvider.notifier).clearCart();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(name.isEmpty ? 'Ticket saved' : 'Ticket "$name" saved')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save ticket: $e'), backgroundColor: AppColors.error),
      );
    }
  }
}

class _SaveTicketDialog extends HookWidget {
  const _SaveTicketDialog();

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController();
    return AlertDialog(
      title: const Text('Save ticket'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Park this order and pick it up later. Add a name so you can find it, '
            'for example a table number.',
            style: AppTextStyles.bodyMd.copyWith(color: AppColors.textSecondary),
          ),
          const Gap(AppSpacing.md),
          TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name (optional)',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => Navigator.of(context).pop(controller.text.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Lists parked tickets; tapping one loads it into the cart.
Future<void> showHeldTicketsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppSpacing.radiusXl)),
    ),
    builder: (_) => const _HeldTicketsSheet(),
  );
}

class _HeldTicketsSheet extends ConsumerWidget {
  const _HeldTicketsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickets = ref.watch(visibleHeldTicketsProvider);

    Future<void> resume(HeldTicket ticket) async {
      final cart = ref.read(orderingProvider).value?.sale;
      final fromTicket = ref.read(openHeldTicketProvider) != null;
      if (cart != null && cart.items.isNotEmpty) {
        final replace = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Replace current order?'),
            content: Text(
              fromTicket
                  ? 'The order on screen goes back to Saved tickets as it was saved. '
                      'Save it first to keep any changes.'
                  : 'The order on screen will be discarded. Save it first if you want to keep it.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Replace'),
              ),
            ],
          ),
        );
        if (replace != true) return;
      }
      ref.read(orderingProvider.notifier).loadSale(ticket.toSale());
      ref.read(heldTicketsProvider.notifier).resume(ticket);
      if (context.mounted) Navigator.of(context).pop();
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Saved tickets', style: AppTextStyles.headingLg, textAlign: TextAlign.center),
            const Gap(AppSpacing.md),
            Flexible(
              child: tickets.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Text('Could not load saved tickets: $e'),
                data: (list) {
                  if (list.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                      child: Text(
                        'No saved tickets. Use Save on an order to park it.',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.bodyMd.copyWith(color: AppColors.textSecondary),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Gap(AppSpacing.sm),
                    itemBuilder: (_, index) {
                      final t = list[index];
                      return _TicketTile(
                        ticket: t,
                        onResume: () => resume(t),
                        onDelete: () => ref.read(heldTicketsProvider.notifier).remove(t.id),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TicketTile extends StatelessWidget {
  const _TicketTile({required this.ticket, required this.onResume, required this.onDelete});

  final HeldTicket ticket;
  final VoidCallback onResume;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final title = ticket.name.isEmpty ? 'Ticket' : ticket.name;
    final saved = DateFormat.jm().format(ticket.savedAt.toLocal());
    return Material(
      color: AppColors.surfaceVariant,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        onTap: onResume,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTextStyles.headingSm),
                    Text(
                      '${ticket.totalQuantity} item${ticket.totalQuantity == 1 ? '' : 's'} · '
                      'PHP ${ticket.total.toStringAsFixed(2)} · saved $saved',
                      style: AppTextStyles.bodySm.copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
                tooltip: 'Delete ticket',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
