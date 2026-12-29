import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/list_end.dart';
import '../../../ui/washi.dart';
import '../../modules/presentation/module_scope.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'item_detail_page.dart' show showPurchaseSheet;
import 'labels.dart';
import '../../../i18n/tr.dart';

/// Put something I own on the wishlist, or take it off.
Future<void> _want(BuildContext context, WidgetRef ref, String id, {required bool on}) => runAction(
  context,
  () => ref.read(collectionActionsProvider).updateItem(id, PatchedItemUpdateRequest(buyAgain: on)),
);

/// The materials that run out soon, side by side above the others: in about how long, and
/// a cart to put them on the wishlist. Nothing when there are none.
class RunningLow extends ConsumerWidget {
  const RunningLow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = const ItemQuery(
      kind: KindEnum.consumable,
      low: true,
    ).inModule(ModuleScope.moduleOf(context));
    final page = ref.watch(itemsProvider(query)).value;
    if (page == null || page.items.isEmpty) return const SizedBox.shrink();
    // The soonest can be on the last page.
    nearEnd(page, page.items.length, () => ref.read(itemsProvider(query).notifier).loadMore());
    final items = [...page.items]..sort((a, b) => (a.daysLeft ?? 0).compareTo(b.daysLeft ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 18, 24, 0),
          child: Text(
            tr('Running low'),
            style: AppTheme.handwritten(
              fontSize: 26,
              height: 1.1,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        SizedBox(
          height: _LowCard.height(context) + 24,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, index) => _LowCard(key: ValueKey(items[index].id), item: items[index]),
          ),
        ),
      ],
    );
  }
}

class _LowCard extends ConsumerWidget {
  const _LowCard({required this.item, super.key});

  final Item item;

  /// As high as its photo, or its two lines when the letters are large.
  static double height(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final text = Theme.of(context).textTheme;
    double line(TextStyle? style) => scaler.scale(style?.fontSize ?? 14) * (style?.height ?? 1.5);
    return 20 + math.max(48, line(text.titleSmall) + line(text.bodySmall));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Theme(
    data: AppTheme.onPaper(context),
    child: Builder(
      builder: (context) => Container(
        width: 254,
        decoration: BoxDecoration(
          color: AppTheme.lit(context, AppTheme.butter),
          borderRadius: BorderRadius.circular(16),
          boxShadow: paperShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => context.push(Routes.item(item.id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 48,
                    child: ItemThumb(photoUrl: item.coverPhoto, kind: item.kind),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(color: AppTheme.ink),
                        ),
                        Text(
                          tr('Lasts {aboutDays}', {'aboutDays': aboutDays(item.daysLeft ?? 0)}),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppTheme.ink),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: item.buyAgain ? tr('On the wishlist') : tr('Add to wishlist'),
                    isSelected: item.buyAgain,
                    color: AppTheme.ink,
                    icon: const Icon(Icons.add_shopping_cart_rounded, size: 22),
                    selectedIcon: const Icon(Icons.check_circle_rounded, color: Color(0xFF2F6B3A)),
                    onPressed: () => _want(context, ref, item.id, on: !item.buyAgain),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// On the page of something owned: how long it still lasts, and buying it again. Only when
/// there's reason to: it runs out soon, it's gone, or it's on the wishlist already.
class BuyAgain extends ConsumerWidget {
  const BuyAgain({required this.item, super.key});

  final ItemDetail item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gone = item.status != StatusEnum.active;
    if (item.archived || !(item.buyAgain || gone || item.daysLeft != null)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final words = switch (item.daysLeft) {
      final days? => tr('Lasts {aboutDays} at the pace you use it.', {
        'aboutDays': aboutDays(days),
      }),
      _ when item.buyAgain => tr('It’s on your wishlist.'),
      _ => tr('Want another one?'),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: TapedSheet(
        tape: const Color(0xFFF5B63F),
        pattern: WashiPattern.zigzag,
        tapeAt: Alignment.topRight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(words, style: theme.textTheme.titleMedium),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => item.buyAgain
                      ? showPurchaseSheet(context, item)
                      : _want(context, ref, item.id, on: true),
                  icon: Icon(
                    item.buyAgain ? Icons.shopping_bag_outlined : Icons.add_shopping_cart_rounded,
                    size: 18,
                  ),
                  label: Text(item.buyAgain ? tr('I bought it') : tr('Add to wishlist')),
                ),
                if (item.buyAgain)
                  TextButton(
                    onPressed: () => _want(context, ref, item.id, on: false),
                    child: Text(tr('Take off the wishlist')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
