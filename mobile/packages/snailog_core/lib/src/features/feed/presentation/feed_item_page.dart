import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../collection/presentation/collection_widgets.dart';
import '../../collection/presentation/labels.dart';
import '../application/feed_providers.dart';
import 'feed_card.dart';
import '../../../ui/responsive.dart';

/// One creation from the feed: the card, its whole story, and everything it used.
class FeedItemPage extends ConsumerWidget {
  const FeedItemPage({required this.itemId, super.key});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(feedItemProvider(itemId));
    final myHandle = ref.watch(myProfileProvider).value?.handle;
    return Scaffold(
      appBar: AppBar(),
      body: AsyncSection(
        value: item,
        onRetry: () => ref.invalidate(feedItemProvider(itemId)),
        builder: (item) => ListView(
          padding: readable(context, const EdgeInsets.only(bottom: 48)),
          children: [
            FeedCard(item: item, expanded: true, myHandle: myHandle),
            if (item.materials.isNotEmpty || item.hiddenMaterials > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _AllMaterials(item: item),
              ),
          ],
        ),
      ),
    );
  }
}

class _AllMaterials extends StatelessWidget {
  const _AllMaterials({required this.item});

  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Made with'),
        for (final material in item.materials)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 44,
                  child: ItemThumb(photoUrl: material.thumbnail, kind: material.kind, iconSize: 18),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(material.name, style: theme.textTheme.bodyLarge),
                      Text(
                        [
                          material.kind.label,
                          if (material.quantity case final quantity?)
                            material.partName == null
                                ? '$quantity'
                                : '$quantity × ${material.partName}',
                        ].join(' · '),
                        style: muted,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (item.hiddenMaterials > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'and ${item.hiddenMaterials} private '
              '${item.hiddenMaterials == 1 ? 'material' : 'materials'}',
              style: muted,
            ),
          ),
      ],
    );
  }
}
