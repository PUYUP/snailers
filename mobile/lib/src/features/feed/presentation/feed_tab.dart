import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../ui/snail.dart';
import '../../../ui/tab_header.dart';
import '../../collection/application/collection_providers.dart' show Paged;
import '../../collection/presentation/collection_widgets.dart';
import '../application/feed_providers.dart';
import 'feed_card.dart';
import '../../modules/presentation/module_scope.dart';

/// The stream of creations from everyone (Latest), and the ones I collected.
class FeedTab extends ConsumerStatefulWidget {
  const FeedTab({super.key});

  @override
  ConsumerState<FeedTab> createState() => _FeedTabState();
}

class _FeedTabState extends ConsumerState<FeedTab> {
  FeedSegment _segment = FeedSegment.latest;
  String? _tag;
  bool _searching = false;

  /// Latest: this hobby's only. Collected spans every hobby.
  FeedQuery get _query => (
    segment: _segment,
    author: null,
    tag: _tag,
    module: _segment == FeedSegment.latest ? ModuleScope.moduleOf(context) : null,
  );

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(myProfileProvider).value;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: FeedList(
          query: _query,
          myHandle: profile?.handle,
          header: [
            TabHeader(
              leading: const AllHobbiesButton(),
              title: _tag == null ? 'Feed' : '#$_tag',
              note: _tag == null ? 'fresh from other desks' : null,
              searchField: !_searching || _tag != null
                  ? null
                  : TextField(
                      key: const Key('feed-search'),
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(hintText: '#hashtag'),
                      onSubmitted: (text) => setState(() {
                        final tag = text.trim().replaceAll('#', '');
                        _tag = tag.isEmpty ? null : tag;
                      }),
                    ),
              actions: [
                IconButton(
                  tooltip: _searching ? 'Close search' : 'Search hashtags',
                  icon: Icon(_searching ? Icons.close : Icons.search),
                  onPressed: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) _tag = null;
                  }),
                ),
              ],
            ),
            if (profile != null && profile.handle == null) const _HandleBanner(),
            SnailFilter(
              labels: const ['Latest', 'Collected'],
              selected: _segment.index,
              onSelected: (index) => setState(() => _segment = FeedSegment.values[index]),
            ),
          ],
          emptyTitle: switch (_segment) {
            FeedSegment.latest => _tag == null ? 'Nothing shared yet' : 'Nothing with #$_tag',
            FeedSegment.collected => 'Nothing collected',
          },
          emptyBody: switch (_segment) {
            FeedSegment.latest => 'Public creations from everyone appear here.',
            FeedSegment.collected => 'Tap the bookmark on a creation to keep it here.',
          },
        ),
      ),
    );
  }
}

class _HandleBanner extends StatelessWidget {
  const _HandleBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Pick your @handle so people know who made what you share.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              TextButton(
                onPressed: () => context.push(Routes.editProfile),
                child: const Text('Set'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Paged feed cards under some header widgets; also used by author pages.
class FeedList extends ConsumerWidget {
  const FeedList({
    required this.query,
    required this.header,
    required this.emptyTitle,
    this.emptyBody,
    this.myHandle,
    super.key,
  });

  final FeedQuery query;
  final List<Widget> header;
  final String emptyTitle;
  final String? emptyBody;
  final String? myHandle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(feedProvider(query));
    return RefreshIndicator(
      onRefresh: () => ref.refresh(feedProvider(query).future),
      child: CustomScrollView(
        slivers: [
          SliverList.list(children: header),
          ...switch (page) {
            AsyncData(:final value) when value.items.isEmpty => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: QuietMessage(title: emptyTitle, body: emptyBody),
              ),
            ],
            AsyncData(:final value) => [_cards(ref, value)],
            _ => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: AsyncSection(
                  value: page,
                  onRetry: () => ref.invalidate(feedProvider(query)),
                  builder: (_) => const SizedBox.shrink(),
                ),
              ),
            ],
          },
        ],
      ),
    );
  }

  Widget _cards(WidgetRef ref, Paged<FeedItem> page) => SliverList.separated(
    itemCount: page.items.length + (page.hasMore ? 1 : 0),
    separatorBuilder: (_, _) => const SizedBox(height: 8),
    itemBuilder: (context, index) {
      if (index == page.items.length) {
        final controller = ref.read(feedProvider(query).notifier);
        WidgetsBinding.instance.addPostFrameCallback((_) => controller.loadMore());
        return const Padding(
          padding: EdgeInsets.all(32),
          child: Center(
            child: SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 1.6),
            ),
          ),
        );
      }
      final item = page.items[index];
      return FeedCard(key: ValueKey(item.id), item: item, myHandle: myHandle);
    },
  );
}
