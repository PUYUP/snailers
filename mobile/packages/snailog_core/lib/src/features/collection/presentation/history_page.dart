import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';
import '../../../ui/responsive.dart';

/// Everything that happened to an item, as a quiet timeline grouped by day.
class HistoryPage extends ConsumerWidget {
  const HistoryPage({required this.itemId, super.key});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(historyProvider(itemId));
    final name = ref.watch(itemProvider(itemId)).value?.name;
    return Scaffold(
      appBar: AppBar(title: Text(name == null ? 'History' : 'History of $name')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(historyProvider(itemId).future),
        child: AsyncSection(
          value: events,
          onRetry: () => ref.invalidate(historyProvider(itemId)),
          builder: (page) => NotificationListener<ScrollEndNotification>(
            // Near the end: fetch the next page.
            onNotification: (notification) {
              if (notification.metrics.extentAfter < 400) {
                ref.read(historyProvider(itemId).notifier).loadMore();
              }
              return false;
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: readable(context, const EdgeInsets.fromLTRB(24, 0, 24, 48)),
              children: [
                const SizedBox(height: 8),
                Text(
                  'This record is permanent: entries are never changed or removed.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                ..._grouped(context, page.items),
                if (page.hasMore)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: page.loadingMore
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 1.6),
                            )
                          : TextButton(
                              onPressed: () =>
                                  ref.read(historyProvider(itemId).notifier).loadMore(),
                              child: const Text('Show older'),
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

  Iterable<Widget> _grouped(BuildContext context, List<ItemEvent> events) sync* {
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    String? day;
    for (final event in events) {
      final at = event.occurredAt.toLocal();
      final label = localizations.formatFullDate(at);
      if (label != day) {
        day = label;
        yield SectionHeader(label);
      }
      yield Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 56,
              child: Text(
                localizations.formatTimeOfDay(TimeOfDay.fromDateTime(at)),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(child: Text(describeEvent(event), style: theme.textTheme.bodyMedium)),
          ],
        ),
      );
    }
  }
}
