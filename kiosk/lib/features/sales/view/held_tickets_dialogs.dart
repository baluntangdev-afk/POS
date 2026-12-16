import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../styles/color_set.dart';
import '../../../theme/pos_design.dart';
import '../../../utils/decimal_formatter.dart';
import '../../../utils/windows_touch_keyboard.dart';
import '../../../widgets/text_box_form_field.dart';
import '../entities/held_ticket.dart';
import '../state/held_tickets_notifier.dart';
import '../state/ordering_notifier.dart';

String _formatTime(DateTime time) => DateFormat.jm().format(time.toLocal());

String _formatDateTime(DateTime time) {
  final local = time.toLocal();
  final now = DateTime.now();
  final sameDay = local.year == now.year && local.month == now.month && local.day == now.day;
  return sameDay ? _formatTime(local) : DateFormat.MMMd().add_jm().format(local);
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Parks the current cart as a saved ticket and starts an empty one.
///
/// Asks for an optional name (table / customer) first. Does nothing for an empty cart.
Future<void> saveCurrentSaleAsTicket(BuildContext context, WidgetRef ref) async {
  final data = ref.read(orderingProvider).value;
  if (data == null || data.sale.items.isEmpty) return;

  final label = await showDialog<String>(
    context: context,
    builder: (_) => const _SaveTicketDialog(),
  );
  WindowsTouchKeyboard.dismiss();
  if (label == null) return; // cancelled

  // The cart may have changed while the dialog was open.
  final latest = ref.read(orderingProvider).value;
  if (latest == null || latest.sale.items.isEmpty) return;

  try {
    await ref
        .read(heldTicketsProvider.notifier)
        .hold(
          sale: latest.sale.copyWith(payment: null),
          savedBy: latest.cashier.fullName,
          label: label,
        );
    ref.read(orderingProvider.notifier).startNewSale();
    if (context.mounted) _toast(context, 'Ticket saved. Open it anytime from "Tickets".');
  } catch (_) {
    if (context.mounted) _toast(context, 'Could not save the ticket. Please try again.');
  }
}

/// Lists the saved tickets so one can be resumed or deleted.
Future<void> showHeldTicketsDialog(BuildContext context) {
  return showDialog<void>(context: context, builder: (_) => const _HeldTicketsDialog());
}

class _SaveTicketDialog extends HookWidget {
  const _SaveTicketDialog();

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController();
    return Dialog(
      backgroundColor: ColorSet.light,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.xl)),
      insetPadding: const EdgeInsets.all(POSSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(POSSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Save Ticket',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: POSColors.textPrimary,
                ),
              ),
              const SizedBox(height: POSSpacing.sm),
              const Text(
                'Park this order so you can serve someone else and finish it later.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: POSColors.textSecondary),
              ),
              const SizedBox(height: POSSpacing.lg),
              TextBoxFormField(
                label: 'Name (optional)',
                hint: 'e.g. Table 5, Maria',
                controller: controller,
                maxLength: 40,
              ),
              const SizedBox(height: POSSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(POSRadius.md),
                        ),
                      ),
                      child: const Text('Cancel', style: TextStyle(fontSize: 17)),
                    ),
                  ),
                  const SizedBox(width: POSSpacing.md),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(controller.text.trim()),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        backgroundColor: ColorSet.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(POSRadius.md),
                        ),
                      ),
                      child: const Text('Save Ticket', style: TextStyle(fontSize: 17)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeldTicketsDialog extends HookConsumerWidget {
  const _HeldTicketsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticketsAsync = ref.watch(heldTicketsProvider);

    Future<void> resume(HeldTicket ticket) async {
      final data = ref.read(orderingProvider).value;
      if (data == null) return;
      final heldTickets = ref.read(heldTicketsProvider.notifier);
      try {
        // Never lose what's in the cart: park it first, then open the chosen ticket.
        var parkedCurrent = false;
        if (data.sale.items.isNotEmpty) {
          await heldTickets.hold(
            sale: data.sale.copyWith(payment: null),
            savedBy: data.cashier.fullName,
            label: 'Previous order',
          );
          parkedCurrent = true;
        }
        await heldTickets.remove(ticket.id);
        ref.read(orderingProvider.notifier).loadSale(ticket.sale);
        if (context.mounted) {
          Navigator.of(context).pop();
          if (parkedCurrent) {
            _toast(context, 'Your previous order was saved as a ticket.');
          }
        }
      } catch (_) {
        if (context.mounted) _toast(context, 'Could not open the ticket. Please try again.');
      }
    }

    Future<void> delete(HeldTicket ticket) async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              title: const Text('Delete ticket?'),
              content: Text(
                '"${ticket.displayName(_formatTime)}" (${ticket.totalAmount.pesoFormatted}) '
                'will be removed permanently.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Keep'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: TextButton.styleFrom(foregroundColor: ColorSet.danger),
                  child: const Text('Delete'),
                ),
              ],
            ),
      );
      if (confirmed ?? false) {
        await ref.read(heldTicketsProvider.notifier).remove(ticket.id);
      }
    }

    return Dialog(
      backgroundColor: ColorSet.light,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.xl)),
      insetPadding: const EdgeInsets.all(POSSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(POSSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Saved Tickets',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: POSColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: POSSpacing.md),
              Flexible(
                child: ticketsAsync.when(
                  loading:
                      () => const Padding(
                        padding: EdgeInsets.all(POSSpacing.xl),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                  error:
                      (_, _) => const Padding(
                        padding: EdgeInsets.all(POSSpacing.xl),
                        child: Center(child: Text('Could not load the saved tickets.')),
                      ),
                  data: (tickets) {
                    if (tickets.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(POSSpacing.xl),
                        child: Center(
                          child: Text(
                            'No saved tickets yet.',
                            style: TextStyle(fontSize: 16, color: POSColors.textSecondary),
                          ),
                        ),
                      );
                    }
                    return ListView.separated(
                      shrinkWrap: true,
                      itemCount: tickets.length,
                      separatorBuilder: (_, _) => const SizedBox(height: POSSpacing.sm),
                      itemBuilder:
                          (context, index) => _TicketTile(
                            ticket: tickets[index],
                            onResume: () => resume(tickets[index]),
                            onDelete: () => delete(tickets[index]),
                          ),
                    );
                  },
                ),
              ),
            ],
          ),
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
    final subtitle = [
      '${ticket.itemCount} item${ticket.itemCount == 1 ? '' : 's'}',
      _formatDateTime(ticket.savedAt),
      if (ticket.savedBy.isNotEmpty) ticket.savedBy,
    ].join('  ·  ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: POSSpacing.md, vertical: POSSpacing.sm),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(POSRadius.lg),
        border: Border.all(color: POSColors.borderDefault),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ticket.displayName(_formatTime),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: POSColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: POSSpacing.sm),
          Text(
            ticket.totalAmount.pesoFormatted,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: ColorSet.primary,
            ),
          ),
          const SizedBox(width: POSSpacing.sm),
          FilledButton(
            onPressed: onResume,
            style: FilledButton.styleFrom(
              backgroundColor: ColorSet.primary,
              minimumSize: const Size(96, 48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(POSRadius.md)),
            ),
            child: const Text('Open'),
          ),
          IconButton(
            tooltip: 'Delete',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline_rounded, color: ColorSet.danger),
          ),
        ],
      ),
    );
  }
}
