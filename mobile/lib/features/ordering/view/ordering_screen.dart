import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/connectivity/connectivity_status_provider.dart';
import '../../../core/services/image_storage_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_gradients.dart';
import '../../../core/theme/app_shadows.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/breakpoints.dart';
import '../../../core/widgets/gradient_filled_button.dart';
import '../../auth/state/auth_providers.dart';
import '../../auth/state/auth_state.dart';
import '../../live_orders/state/cartivo_products_sync_provider.dart';
import '../../live_orders/view/cartivo_sync_banner.dart';
import '../../settings/state/store_info_notifier.dart';
import '../entities/line_item.dart';
import '../entities/sale.dart';
import '../state/ordering_notifier.dart';
import 'modifier_dialog.dart';

class OrderingScreen extends HookConsumerWidget {
  const OrderingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useEffect(() {
      Future.microtask(() async {
        unawaited(ref.read(orderingProvider.notifier).refresh());
        final sync = ref.read(cartivoProductsSyncProvider.notifier);
        // Offline syncs would fail and flag the banner on every open.
        if (await ref.read(isOnlineProvider.future)) await sync.retry();
      });
      return null;
    }, const []);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/dashboard');
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('New Order'),
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            onPressed: () {
              context.go('/dashboard');
            },
            icon: Icon(Icons.arrow_back),
          ),
          actions: [_StoreHeader()],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            if (Breakpoints.isTablet(constraints.maxWidth)) {
              return const _TabletLayout();
            }
            return const _PhoneLayout();
          },
        ),
      ),
    );
  }
}

class _TabletLayout extends StatelessWidget {
  const _TabletLayout();

  @override
  Widget build(BuildContext context) {
    return const Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _ProductSection()),
        SizedBox(width: 320, child: _CartPanel()),
      ],
    );
  }
}

// ── Phone: full-width product grid + floating cart bar ─────────────────────────

class _PhoneLayout extends HookConsumerWidget {
  const _PhoneLayout();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cartCount = ref.watch(
      orderingProvider.select((s) => s.value?.sale.totalQuantity ?? 0),
    );
    final cartTotal = ref.watch(
      orderingProvider.select((s) => s.value?.sale.total ?? 0),
    );

    return Stack(
      children: [
        const _ProductSection(),
        if (cartCount > 0)
          Positioned(
            bottom: AppSpacing.md,
            left: AppSpacing.lg,
            right: AppSpacing.lg,
            child: _CartBar(
              itemCount: cartCount,
              total: cartTotal,
              onTap: () => _showCartBottomSheet(context),
            ),
          ),
      ],
    );
  }

  void _showCartBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusXl),
        ),
      ),
      builder:
          (ctx) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.75,
            minChildSize: 0.4,
            maxChildSize: 0.95,
            builder:
                (_, controller) => const _CartPanel(scrollController: null),
          ),
    );
  }
}

// ── Product section (chips + grid) ────────────────────────────────────────────

class _ProductSection extends HookConsumerWidget {
  const _ProductSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final query = useState('');
    final isSyncing = ref.watch(cartivoProductsSyncProvider) != null;
    final expanded = useState(false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5.0,
      children: [
        const CartivoSyncBanner(),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              Widget header({required bool open}) => Container(
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(AppSpacing.radiusXl),
                  ),
                  boxShadow: AppShadows.card,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SearchField(
                      controller: controller,
                      onChanged: (v) => query.value = v.trim().toLowerCase(),
                      onClear: () {
                        controller.clear();
                        query.value = '';
                      },
                      trailing: _RetrySyncButton(isSyncing: isSyncing),
                    ),
                    _CategoryChipRow(
                      query: query.value,
                      expanded: open,
                      maxExpandedHeight: constraints.maxHeight * 0.5,
                      onToggle: () => expanded.value = !expanded.value,
                    ),
                    const Gap(AppSpacing.xs),
                  ],
                ),
              );

              return Stack(
                children: [
                  // The invisible collapsed header holds the grid's place, so
                  // the real header can grow over the grid without pushing it.
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 5.0,
                    children: [
                      ExcludeFocus(
                        child: Visibility.maintain(
                          visible: false,
                          child: header(open: false),
                        ),
                      ),
                      Expanded(child: _ProductGrid(query: query.value)),
                    ],
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: !expanded.value,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => expanded.value = false,
                        child: AnimatedOpacity(
                          opacity: expanded.value ? 1 : 0,
                          duration: const Duration(milliseconds: 260),
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.18),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: header(open: expanded.value),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final Widget? trailing;

  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onClear,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: _buildTextField()),
          if (trailing != null) ...[const Gap(AppSpacing.sm), trailing!],
        ],
      ),
    );
  }

  Widget _buildTextField() {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: AppTextStyles.bodyMd,
      decoration: InputDecoration(
        hintText: 'Search products or categories',
        hintStyle: AppTextStyles.bodyMd.copyWith(color: AppColors.textDisabled),
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: AppColors.textSecondary,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder:
              (_, value, _) =>
                  value.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                        onPressed: onClear,
                        icon: const Icon(Icons.close_rounded),
                        tooltip: 'Clear search',
                      ),
        ),
        isDense: true,
        filled: true,
        fillColor: AppColors.surfaceVariant,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 2,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
    );
  }
}

class _RetrySyncButton extends ConsumerWidget {
  final bool isSyncing;

  const _RetrySyncButton({required this.isSyncing});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      onPressed:
          isSyncing
              ? null
              : () => ref.read(cartivoProductsSyncProvider.notifier).retry(),
      tooltip: 'Retry product sync',
      style: IconButton.styleFrom(
        backgroundColor: AppColors.primary.withValues(alpha: 0.1),
        foregroundColor: AppColors.primary,
        disabledBackgroundColor: AppColors.surfaceVariant,
        disabledForegroundColor: AppColors.textDisabled,
      ),
      icon:
          isSyncing
              ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
              : const Icon(Icons.refresh_rounded),
    );
  }
}

// ── Store branding header ───────────────────────────────────────────────────────

class _StoreHeader extends ConsumerWidget {
  const _StoreHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeName = ref.watch(
      storeInfoProvider.select((s) => s.value?.storeName),
    );
    final authState = ref.watch(authNotifierProvider);
    final cashierName =
        authState is AuthAuthenticated ? authState.user.name : null;
    final displayName =
        storeName?.isNotEmpty == true ? storeName! : 'New Order';

    // AppBar lays out `actions` with unbounded width, so an `Expanded` here
    // would throw ("incoming width constraints are unbounded"). Bound the
    // widget ourselves and use `Flexible` for the text column instead.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 200),
      child: Padding(
        padding: const EdgeInsets.only(right: AppSpacing.md),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: AppGradients.primary,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Text(
                _initialsOf(displayName),
                style: AppTextStyles.labelMd.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const Gap(AppSpacing.sm),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayName,
                    style: AppTextStyles.headingSm,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (cashierName != null && cashierName.isNotEmpty)
                    Text(
                      'Cashier: $cashierName',
                      style: AppTextStyles.bodySm.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _initialsOf(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

// ── Category chips ─────────────────────────────────────────────────────────────

const _collapsedRows = 2;
const _chipHeight = 44.0;

typedef _Entry = ({String? id, String label});

// Categories to show (after search filtering) as chip entries, "All" first.
({List<_Entry> entries, String? selectedId}) _watchCategories(
  WidgetRef ref,
  String query,
) {
  final allGroups = ref.watch(
    orderingProvider.select((s) => s.value?.groups ?? const []),
  );
  final allProducts = ref.watch(
    orderingProvider.select((s) => s.value?.allProducts ?? const []),
  );
  final selectedId = ref.watch(
    orderingProvider.select((s) => s.value?.selectedGroupId),
  );

  final groups =
      query.isEmpty
          ? allGroups
          : allGroups.where((g) {
            if (g.id == selectedId) return true;
            if (g.name.toLowerCase().contains(query)) return true;
            return allProducts.any(
              (p) => p.groupId == g.id && p.name.toLowerCase().contains(query),
            );
          }).toList();

  if (groups.isEmpty) {
    return (entries: const <_Entry>[], selectedId: selectedId);
  }
  return (
    entries: [
      (id: null, label: 'All'),
      for (final g in groups) (id: g.id, label: g.name),
    ],
    selectedId: selectedId,
  );
}

({List<int> order, int visible}) _arrangeCategories(
  BuildContext context,
  List<_Entry> entries,
  String? selectedId,
  double width,
) {
  final inner = width - AppSpacing.lg * 2;
  final widths = [for (final e in entries) _chipWidth(context, e.label)];
  final moreWidth = _chipWidth(
    context,
    '+${entries.length} more',
    hasIcon: true,
  );

  var order = List<int>.generate(entries.length, (i) => i);
  var visible = _fitCount([for (final i in order) widths[i]], inner, moreWidth);

  final selectedIndex = entries.indexWhere((e) => e.id == selectedId);
  if (selectedIndex >= visible) {
    order = [
      0,
      selectedIndex,
      ...order.skip(1).where((i) => i != selectedIndex),
    ];
    visible = _fitCount([for (final i in order) widths[i]], inner, moreWidth);
  }
  return (order: order, visible: visible);
}

// Two rows of chips plus a toggle. Expanded, it lists every category and the
// parent header grows to wrap them (the first chips never move).
class _CategoryChipRow extends ConsumerWidget {
  final String query;
  final bool expanded;
  final double maxExpandedHeight;
  final VoidCallback onToggle;

  const _CategoryChipRow({
    required this.query,
    required this.expanded,
    required this.maxExpandedHeight,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:entries, :selectedId) = _watchCategories(ref, query);
    if (entries.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final (:order, :visible) = _arrangeCategories(
          context,
          entries,
          selectedId,
          constraints.maxWidth,
        );

        return AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: expanded ? maxExpandedHeight : double.infinity,
            ),
            child: SingleChildScrollView(
              physics: expanded ? null : const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final i in expanded ? order : order.take(visible))
                    _Chip(
                      label: entries[i].label,
                      isSelected: selectedId == entries[i].id,
                      onTap: () {
                        ref
                            .read(orderingProvider.notifier)
                            .selectGroup(entries[i].id);
                        if (expanded) onToggle();
                      },
                    ),
                  if (visible < entries.length)
                    _Chip(
                      label:
                          expanded
                              ? 'Show less'
                              : '+${entries.length - visible} more',
                      icon:
                          expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                      isSelected: false,
                      onTap: onToggle,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

double _chipWidth(BuildContext context, String label, {bool hasIcon = false}) {
  final painter = TextPainter(
    text: TextSpan(
      text: label,
      style: AppTextStyles.labelMd.copyWith(fontWeight: FontWeight.w700),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.ceilToDouble() + AppSpacing.md * 2 + (hasIcon ? 22 : 0);
}

int _wrapRows(List<double> widths, double maxWidth) {
  var rows = 1;
  var x = 0.0;
  for (final w in widths) {
    final next = x == 0 ? w : x + AppSpacing.sm + w;
    if (next > maxWidth && x != 0) {
      rows++;
      x = w;
    } else {
      x = next;
    }
  }
  return rows;
}

// How many chips fit in the collapsed rows, leaving room for the "more" chip.
int _fitCount(List<double> widths, double maxWidth, double moreWidth) {
  if (_wrapRows(widths, maxWidth) <= _collapsedRows) return widths.length;
  var n = widths.length;
  while (n > 0 &&
      _wrapRows([...widths.take(n), moreWidth], maxWidth) > _collapsedRows) {
    n--;
  }
  return n;
}

class _Chip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? icon;

  const _Chip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? Colors.white : AppColors.textSecondary;
    return Semantics(
      button: true,
      selected: isSelected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          height: _chipHeight,
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            gradient: isSelected ? AppGradients.primary : null,
            color: isSelected ? null : AppColors.surfaceVariant,
            borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
            boxShadow:
                isSelected
                    ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                    : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                label,
                style: AppTextStyles.labelMd.copyWith(
                  color: icon != null ? AppColors.primary : color,
                  fontWeight:
                      isSelected || icon != null
                          ? FontWeight.w700
                          : FontWeight.w500,
                ),
              ),
              if (icon != null) ...[
                const Gap(AppSpacing.xs),
                Icon(icon, size: 18, color: AppColors.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductGrid extends ConsumerWidget {
  final String query;

  const _ProductGrid({required this.query});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> onRefresh() =>
        ref.read(cartivoProductsSyncProvider.notifier).retry();

    final state = ref.watch(
      orderingProvider.select(
        (s) => s.whenData(
          (d) => (
            allProducts: d.allProducts,
            groups: d.groups,
            selectedGroupId: d.selectedGroupId,
          ),
        ),
      ),
    );

    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error:
          (e, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: AppColors.error,
                ),
                const Gap(AppSpacing.md),
                Text(
                  'Failed to load products',
                  style: AppTextStyles.headingSm.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const Gap(AppSpacing.sm),
                FilledButton.icon(
                  onPressed: () => ref.invalidate(orderingProvider),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
      data: (catalog) {
        final groupById = {for (final g in catalog.groups) g.id: g.name};

        final products =
            catalog.allProducts.where((p) {
              if (catalog.selectedGroupId != null &&
                  p.groupId != catalog.selectedGroupId) {
                return false;
              }
              if (query.isNotEmpty) {
                final inName = p.name.toLowerCase().contains(query);
                final inCategory = (groupById[p.groupId] ?? '')
                    .toLowerCase()
                    .contains(query);
                if (!inName && !inCategory) return false;
              }
              return true;
            }).toList();

        final available = products.where((p) => p.isAvailable).toList();
        final soldOut = products.where((p) => !p.isAvailable).toList();
        final orderedProducts = [...available, ...soldOut];
        if (orderedProducts.isEmpty) {
          return RefreshIndicator(
            onRefresh: onRefresh,
            child: LayoutBuilder(
              builder:
                  (context, constraints) => SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: constraints.maxHeight,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 88,
                              height: 88,
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(
                                  alpha: 0.08,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.restaurant_menu_rounded,
                                size: 40,
                                color: AppColors.primary.withValues(alpha: 0.5),
                              ),
                            ),
                            const Gap(AppSpacing.md),
                            Text(
                              query.isEmpty
                                  ? 'No products available'
                                  : 'No matches found',
                              style: AppTextStyles.headingSm.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ),
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 600 ? 3 : 2;
            return RefreshIndicator(
              onRefresh: onRefresh,
              child: GridView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.md,
                  100,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  childAspectRatio: 0.68,
                  crossAxisSpacing: AppSpacing.sm,
                  mainAxisSpacing: AppSpacing.sm,
                ),
                itemCount: orderedProducts.length,
                itemBuilder:
                    (_, i) => RepaintBoundary(
                      child: _ProductCard(
                        product: orderedProducts[i],
                        groupName: groupById[orderedProducts[i].groupId] ?? '',
                      ),
                    ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ProductCard extends ConsumerWidget {
  final OrderProduct product;
  final String groupName;

  const _ProductCard({required this.product, required this.groupName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final soldOut = !product.isAvailable;
    const radius = 20.0;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.divider.withValues(alpha: 0.6)),
        boxShadow: soldOut ? null : AppShadows.card,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap:
              soldOut
                  ? null
                  : () async {
                    final item = await showModifierDialog(
                      context,
                      product: product,
                      groupName: groupName,
                    );
                    if (item != null) {
                      ref.read(orderingProvider.notifier).addItem(item);
                    }
                  },
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 5,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius - 8),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColorFiltered(
                          colorFilter:
                              soldOut
                                  ? const ColorFilter.mode(
                                    Colors.grey,
                                    BlendMode.saturation,
                                  )
                                  : const ColorFilter.mode(
                                    Colors.transparent,
                                    BlendMode.dst,
                                  ),
                          child: _ProductImage(imageUrl: product.imageUrl),
                        ),
                        if (soldOut)
                          Container(
                            color: Colors.white.withValues(alpha: 0.6),
                            alignment: Alignment.center,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.textPrimary,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Sold out',
                                style: AppTextStyles.labelMd.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (groupName.isNotEmpty)
                          Text(
                            groupName.toUpperCase(),
                            style: AppTextStyles.labelMd.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 10,
                              letterSpacing: 0.8,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        const Gap(2),
                        Text(
                          product.name,
                          style: AppTextStyles.labelLg.copyWith(
                            fontWeight: FontWeight.w600,
                            color:
                                soldOut
                                    ? AppColors.textDisabled
                                    : AppColors.textPrimary,
                            height: 1.2,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '₱${product.price.toStringAsFixed(2)}',
                                style: AppTextStyles.labelLg.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color:
                                      soldOut
                                          ? AppColors.textDisabled
                                          : AppColors.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (!soldOut)
                              Container(
                                width: 32,
                                height: 32,
                                decoration: const BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.add_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductImage extends StatelessWidget {
  final String? imageUrl;

  const _ProductImage({this.imageUrl});

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    if (url == null || url.isEmpty) return _Placeholder();
    return LayoutBuilder(
      builder: (context, constraints) {
        final ImageProvider source =
            ImageStorageService.isNetworkUrl(url)
                ? CachedNetworkImageProvider(url)
                : FileImage(File(url));
        // Decode at tile size, not full resolution, so a big catalog doesn't
        // exhaust memory.
        final box =
            constraints.biggest * MediaQuery.devicePixelRatioOf(context);
        final image =
            box.isFinite && !box.isEmpty
                ? _CoverResizeImage(
                  source,
                  width: box.width.ceil(),
                  height: box.height.ceil(),
                )
                : source;
        return Image(
          image: image,
          fit: BoxFit.cover,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded) return child;
            final loaded = frame != null;
            final duration =
                MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 500);
            return Stack(
              fit: StackFit.expand,
              children: [
                AnimatedOpacity(
                  opacity: loaded ? 0 : 1,
                  duration: duration,
                  child: _Placeholder(),
                ),
                AnimatedOpacity(
                  opacity: loaded ? 1 : 0,
                  duration: duration,
                  curve: Curves.easeOut,
                  child: child,
                ),
              ],
            );
          },
          errorBuilder: (context, error, stackTrace) => _Placeholder(),
        );
      },
    );
  }
}

/// Decodes [imageProvider] just large enough to cover a [width] x [height]
/// box, keeping the image's own aspect ratio and never upscaling.
class _CoverResizeImage extends ImageProvider<_CoverResizeKey> {
  const _CoverResizeImage(
    this.imageProvider, {
    required this.width,
    required this.height,
  });

  final ImageProvider imageProvider;
  final int width;
  final int height;

  @override
  Future<_CoverResizeKey> obtainKey(ImageConfiguration configuration) =>
      imageProvider
          .obtainKey(configuration)
          .then((key) => _CoverResizeKey(key, width, height));

  @override
  ImageStreamCompleter loadImage(
    _CoverResizeKey key,
    ImageDecoderCallback decode,
  ) {
    return imageProvider.loadImage(
      key.providerKey,
      (buffer, {getTargetSize}) => decode(
        buffer,
        // Runs once the header is read, so the real aspect ratio is known.
        getTargetSize: (intrinsicWidth, intrinsicHeight) {
          final scale = math.max(
            width / intrinsicWidth,
            height / intrinsicHeight,
          );
          if (scale >= 1) return const ui.TargetImageSize();
          return ui.TargetImageSize(
            width: (intrinsicWidth * scale).ceil(),
            height: (intrinsicHeight * scale).ceil(),
          );
        },
      ),
    );
  }
}

@immutable
class _CoverResizeKey {
  const _CoverResizeKey(this.providerKey, this.width, this.height);

  final Object providerKey;
  final int width;
  final int height;

  @override
  bool operator ==(Object other) =>
      other is _CoverResizeKey &&
      other.providerKey == providerKey &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(providerKey, width, height);
}

class _Placeholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.14),
            AppColors.secondary.withValues(alpha: 0.28),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.7),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.fastfood_rounded,
            size: 28,
            color: AppColors.primary.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }
}

// ── Cart bar (phone only) ─────────────────────────────────────────────────────

class _CartBar extends StatelessWidget {
  final int itemCount;
  final double total;
  final VoidCallback onTap;

  const _CartBar({
    required this.itemCount,
    required this.total,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        decoration: BoxDecoration(
          gradient: AppGradients.primary,
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.4),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
              ),
              child: Text(
                '$itemCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
            const Gap(AppSpacing.sm),
            Flexible(
              child: Text(
                'View Cart',
                style: AppTextStyles.bodyMd.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Spacer(),
            Flexible(
              child: Text(
                'PHP ${total.toStringAsFixed(2)}',
                style: AppTextStyles.headingSm.copyWith(color: Colors.white),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
            const Gap(AppSpacing.sm),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              size: 14,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Cart panel (tablet side + phone bottom sheet) ─────────────────────────────

class _CartPanel extends HookConsumerWidget {
  final ScrollController? scrollController;

  const _CartPanel({this.scrollController});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(orderingProvider.select((s) => s.value));

    final items = state?.sale.items ?? const [];

    return Container(
      color: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Panel header
          Container(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.divider)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_rounded,
                      size: 20,
                      color: AppColors.primary,
                    ),
                    const Gap(AppSpacing.sm),
                    Text('Current Order', style: AppTextStyles.headingSm),
                    const Spacer(),
                    if (items.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusFull,
                          ),
                        ),
                        child: Text(
                          '${state!.sale.totalQuantity}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (items.isNotEmpty) ...[
                      const Gap(AppSpacing.sm),
                      TextButton(
                        onPressed: () {
                          ref.read(orderingProvider.notifier).clearCart();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.error,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Clear'),
                      ),
                    ],
                  ],
                ),
                if (state != null) ...[
                  const Gap(AppSpacing.sm),
                  _SaleTypeSelector(
                    selected: state.sale.type,
                    onChanged:
                        (t) =>
                            ref.read(orderingProvider.notifier).setSaleType(t),
                  ),
                ],
              ],
            ),
          ),

          Expanded(
            child:
                items.isEmpty
                    ? const _EmptyCartState()
                    : SingleChildScrollView(
                      controller: scrollController,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final item in items) ...[
                            _CartItemRow(key: ValueKey(item.id), item: item),
                            const Gap(AppSpacing.sm),
                          ],
                          _CartFooter(sale: state!.sale),
                        ],
                      ),
                    ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCartState extends StatelessWidget {
  const _EmptyCartState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.surfaceVariant,
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
            ),
            child: const Icon(
              Icons.shopping_cart_outlined,
              size: 28,
              color: AppColors.textDisabled,
            ),
          ),
          const Gap(AppSpacing.md),
          Text(
            'Cart is empty',
            style: AppTextStyles.headingSm.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const Gap(4),
          Text(
            'Tap a product to add',
            style: AppTextStyles.bodySm.copyWith(color: AppColors.textDisabled),
          ),
        ],
      ),
    );
  }
}

// ── Cart item row (expandable) ────────────────────────────────────────────────

class _CartItemRow extends HookConsumerWidget {
  final LineItem item;

  const _CartItemRow({super.key, required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expanded = useState(false);
    final notifier = ref.read(orderingProvider.notifier);
    final notesController = useTextEditingController(text: item.notes ?? '');
    final notesFocus = useFocusNode();

    useEffect(() {
      void onFocusLost() {
        if (!notesFocus.hasFocus) {
          notifier.updateNotes(item.id, notesController.text);
        }
      }

      notesFocus.addListener(onFocusLost);
      return () => notesFocus.removeListener(onFocusLost);
    }, const []);

    final modSummary = item.modifiers
        .expand((g) => g.selected.map((o) => o.name))
        .join(', ');

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color:
            expanded.value
                ? AppColors.primary.withValues(alpha: 0.05)
                : AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: expanded.value ? AppColors.primary : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => expanded.value = !expanded.value,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm + 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.variantName.isEmpty
                              ? item.productName
                              : '${item.productName} (${item.variantName})',
                          style: AppTextStyles.labelLg.copyWith(
                            fontWeight: FontWeight.w700,
                            color:
                                expanded.value
                                    ? AppColors.primary
                                    : AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const Gap(2),
                        Wrap(
                          spacing: 4,
                          children: [
                            Text(
                              'x${item.quantity}',
                              style: AppTextStyles.bodySm.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            if (modSummary.isNotEmpty)
                              Text(
                                modSummary,
                                style: AppTextStyles.bodySm.copyWith(
                                  color: AppColors.textDisabled,
                                ),
                              ),
                            if (item.discount != null) const _DiscountBadge(),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Gap(AppSpacing.sm),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (item.discount != null) ...[
                        Text(
                          'PHP ${item.lineSubtotal.toStringAsFixed(2)}',
                          style: AppTextStyles.bodySm.copyWith(
                            color: AppColors.textDisabled,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ],
                      Text(
                        'PHP ${item.lineTotal.toStringAsFixed(2)}',
                        style: AppTextStyles.labelLg.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Expanded controls
          if (expanded.value) ...[
            const Divider(height: 1, color: AppColors.divider),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm + 2,
                AppSpacing.sm,
                AppSpacing.sm + 2,
                AppSpacing.sm + 2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Qty',
                        style: AppTextStyles.labelMd.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const Gap(AppSpacing.sm),
                      _MiniStepper(
                        quantity: item.quantity,
                        onDecrease:
                            () => notifier.updateQuantity(
                              item.id,
                              item.quantity - 1,
                            ),
                        onIncrease:
                            () => notifier.updateQuantity(
                              item.id,
                              item.quantity + 1,
                            ),
                        locked: item.discount != null,
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => notifier.removeItem(item.id),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.errorLight,
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusFull,
                            ),
                          ),
                          child: const Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Gap(AppSpacing.sm),
                  Text(
                    'NOTES',
                    style: AppTextStyles.labelMd.copyWith(
                      color: AppColors.textDisabled,
                      letterSpacing: 0.8,
                      fontSize: 10,
                    ),
                  ),
                  const Gap(4),
                  TextField(
                    controller: notesController,
                    focusNode: notesFocus,
                    onSubmitted: (v) => notifier.updateNotes(item.id, v),
                    style: AppTextStyles.bodySm,
                    decoration: InputDecoration(
                      hintText: 'e.g. no onions…',
                      hintStyle: AppTextStyles.bodySm.copyWith(
                        color: AppColors.textDisabled,
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xs + 2,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusSm,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusSm,
                        ),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusSm,
                        ),
                        borderSide: const BorderSide(
                          color: AppColors.primary,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                  if (item.discount != null) ...[
                    const Gap(AppSpacing.xs),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Discount: PHP ${item.discountAmount.toStringAsFixed(2)}',
                            style: AppTextStyles.labelMd.copyWith(
                              color: AppColors.warning,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => notifier.removeDiscount(item.id),
                          icon: const Icon(Icons.close_rounded, size: 16),
                          label: const Text('Remove Discount'),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.error,
                            minimumSize: const Size(0, 36),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DiscountBadge extends StatelessWidget {
  const _DiscountBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm - 4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.local_offer_rounded,
            size: 9,
            color: AppColors.warning,
          ),
          const Gap(2),
          Text(
            'Disc.',
            style: AppTextStyles.bodySm.copyWith(
              color: AppColors.warning,
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStepper extends StatelessWidget {
  final int quantity;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;
  final bool locked;

  const _MiniStepper({
    required this.quantity,
    required this.onDecrease,
    required this.onIncrease,
    this.locked = false,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: locked ? 0.4 : 1.0,
      child: AbsorbPointer(
        absorbing: locked,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MiniBtn(
                icon: Icons.remove_rounded,
                onTap: quantity > 1 ? onDecrease : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: Text(
                  '$quantity',
                  style: AppTextStyles.labelLg.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _MiniBtn(
                icon: Icons.add_rounded,
                filled: true,
                onTap: onIncrease,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;

  const _MiniBtn({required this.icon, this.onTap, this.filled = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color:
              filled
                  ? AppColors.primary
                  : AppColors.primary.withValues(alpha: 0.1),
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          size: 14,
          color:
              filled
                  ? Colors.white
                  : (onTap != null
                      ? AppColors.primary
                      : AppColors.textDisabled),
        ),
      ),
    );
  }
}

// ── Cart footer ───────────────────────────────────────────────────────────────

class _CartFooter extends ConsumerWidget {
  final Sale sale;

  const _CartFooter({required this.sale});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
        color: AppColors.surface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Totals
          _TotalRow('Subtotal', sale.subtotal, secondary: true),
          if (sale.totalDiscount > 0)
            _TotalRow('Discount', -sale.totalDiscount, secondary: true),
          const Gap(AppSpacing.xs),
          _TotalRow('Total', sale.total, large: true),
          const Gap(AppSpacing.sm),
          // Order discount
          OutlinedButton.icon(
            onPressed: () => context.push('/order/discount'),
            icon: const Icon(Icons.local_offer_outlined, size: 16),
            label: Text(
              sale.totalDiscount > 0
                  ? 'Discount: PHP ${sale.totalDiscount.toStringAsFixed(2)}'
                  : 'Apply Order Discount',
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
              minimumSize: const Size(0, 40),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
          ),
          const Gap(AppSpacing.sm),
          // Checkout button
          GradientFilledButton(
            onPressed: () {
              if (Navigator.of(context).canPop()) Navigator.of(context).pop();
              context.push('/order/payment');
            },
            minHeight: AppSpacing.touchPreferred,
            borderRadius: AppSpacing.radiusLg,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Proceed to Payment',
                  style: AppTextStyles.headingSm.copyWith(color: Colors.white),
                ),
                const Gap(AppSpacing.sm),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sale type selector ─────────────────────────────────────────────────────────

class _SaleTypeSelector extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onChanged;

  const _SaleTypeSelector({required this.selected, required this.onChanged});

  static const _types = [
    ('dine_in', 'Dine In', Icons.restaurant_rounded),
    ('take_out', 'Take Out', Icons.takeout_dining_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children:
          _types.map((t) {
            final (key, label, icon) = t;
            final isSel = selected == key;
            return Expanded(
              child: GestureDetector(
                onTap: () => onChanged(key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  margin: const EdgeInsets.only(right: AppSpacing.sm),
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: isSel ? AppColors.primary : AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(
                      color: isSel ? AppColors.primary : AppColors.border,
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        icon,
                        size: 18,
                        color: isSel ? Colors.white : AppColors.textSecondary,
                      ),
                      const Gap(2),
                      Text(
                        label,
                        style: AppTextStyles.labelMd.copyWith(
                          fontSize: 11,
                          color: isSel ? Colors.white : AppColors.textSecondary,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
    );
  }
}

class _TotalRow extends StatelessWidget {
  final String label;
  final double amount;
  final bool secondary;
  final bool large;

  const _TotalRow(
    this.label,
    this.amount, {
    this.secondary = false,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style:
                  large
                      ? AppTextStyles.headingSm
                      : AppTextStyles.bodyMd.copyWith(
                        color: AppColors.textSecondary,
                      ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Gap(AppSpacing.sm),
          Text(
            amount < 0
                ? '-PHP ${(-amount).toStringAsFixed(2)}'
                : 'PHP ${amount.toStringAsFixed(2)}',
            style:
                large
                    ? AppTextStyles.priceMd.copyWith(color: AppColors.primary)
                    : AppTextStyles.bodyMd.copyWith(
                      color:
                          secondary
                              ? AppColors.textSecondary
                              : AppColors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
          ),
        ],
      ),
    );
  }
}
