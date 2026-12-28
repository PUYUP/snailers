import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../ui/snail.dart';
import '../../../ui/tab_header.dart';
import '../application/feed_providers.dart';
import 'activity_list.dart';
import 'feed_card.dart';
import 'makers_to_follow.dart';
import '../../modules/presentation/module_scope.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationsBell;
import '../../../i18n/tr.dart';

/// The stream of creations from everyone (Latest), and the ones I collected.
class FeedTab extends ConsumerStatefulWidget {
  const FeedTab({super.key});

  @override
  ConsumerState<FeedTab> createState() => _FeedTabState();
}

class _FeedTabState extends ConsumerState<FeedTab> {
  FeedSegment _segment = FeedSegment.latest;
  FeedShow _show = FeedShow.all;
  String? _tag;
  bool _searching = false;

  /// Latest: this hobby's only. Collected spans every hobby.
  FeedQuery get _query => (
    segment: _segment,
    author: null,
    tag: _tag,
    module: _segment == FeedSegment.latest ? ModuleScope.moduleOf(context) : null,
    show: _show,
  );

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(myProfileProvider).value;
    return Scaffold(
      // The header reaches under the status bar itself.
      body: SafeArea(
        top: false,
        bottom: false,
        child: HeaderLayout(
          header: TabHeader(
            leading: const HomeButton(),
            title: _tag == null ? tr('Feed') : '#$_tag',
            searchField: !_searching || _tag != null
                ? null
                : HeaderSearch(
                    key: const Key('feed-search'),
                    hint: tr('#hashtag'),
                    onSubmitted: (text) => setState(() {
                      final tag = text.trim().replaceAll('#', '');
                      _tag = tag.isEmpty ? null : tag;
                    }),
                  ),
            actions: [
              const NotificationsBell(),
              IconButton(
                tooltip: _searching ? tr('Close search') : tr('Search hashtags'),
                icon: Icon(_searching ? Icons.close : Icons.search),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) _tag = null;
                }),
              ),
            ],
          ),
          child: _list(
            myHandle: profile?.handle,
            header: [
              HeaderLayout.room,
              if (profile != null && profile.handle == null) const _HandleBanner(),
              FilterTabs(
                labels: [tr('Latest'), tr('Collected')],
                selected: _segment.index,
                onSelected: (index) => setState(() => _segment = FeedSegment.values[index]),
              ),
              _ShowOnly(_show, onSelected: (show) => setState(() => _show = show)),
              if (_segment == FeedSegment.latest && _tag == null && _show == FeedShow.all)
                const MakersToFollow(),
            ],
            emptyTitle: switch (_segment) {
              _ when _show != FeedShow.all && _tag == null => tr('None of these yet'),
              FeedSegment.latest =>
                _tag == null ? tr('Nothing shared yet') : tr('Nothing with #{tag}', {'tag': _tag}),
              FeedSegment.collected => tr('Nothing collected'),
            },
            emptyBody: switch (_segment) {
              FeedSegment.latest => tr(
                'What people make and share, and when they go live, shows here.',
              ),
              FeedSegment.collected => tr('Tap the bookmark on a creation to keep it here.'),
            },
          ),
        ),
      ),
    );
  }

  /// Latest is this hobby's activity stream; Collected and a #hashtag list creations.
  Widget _list({
    required String? myHandle,
    required List<Widget> header,
    required String emptyTitle,
    required String emptyBody,
  }) => _segment == FeedSegment.latest && _tag == null
      ? ActivityList(
          query: (module: ModuleScope.moduleOf(context), author: null, show: _show),
          myHandle: myHandle,
          header: header,
          emptyTitle: emptyTitle,
          emptyBody: emptyBody,
        )
      : FeedList(
          query: _query,
          myHandle: myHandle,
          header: header,
          emptyTitle: emptyTitle,
          emptyBody: emptyBody,
        );
}

/// Everything, or only one of the kinds the badges on the cards tell apart.
class _ShowOnly extends StatelessWidget {
  const _ShowOnly(this.show, {required this.onSelected});

  final FeedShow show;
  final ValueChanged<FeedShow> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
    child: Row(
      spacing: 8,
      children: [
        for (final one in FeedShow.toChoose)
          ChoiceChip(
            showCheckmark: false,
            label: Text(switch (one) {
              FeedShow.live => tr('Live'),
              FeedShow.creation => tr('Creations'),
              FeedShow.page => tr('Digital journal'),
              _ => tr('All'),
            }),
            selected: one == show,
            onSelected: (_) => onSelected(one),
          ),
      ],
    ),
  );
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
                  tr('Pick your @handle so people know who made what you share.'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              TextButton(onPressed: () => context.push(Routes.editProfile), child: Text(tr('Set'))),
            ],
          ),
        ),
      ),
    );
  }
}

/// Paged creations under some header widgets: collected, #hashtag, an author's page.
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
    return PagedCards<FeedItem>(
      page: ref.watch(feedProvider(query)),
      header: header,
      emptyTitle: emptyTitle,
      emptyBody: emptyBody,
      onRefresh: () => ref.refresh(feedProvider(query).future),
      onRetry: () => ref.invalidate(feedProvider(query)),
      onLoadMore: () => ref.read(feedProvider(query).notifier).loadMore(),
      card: (context, item) => FeedCard(key: ValueKey(item.id), item: item, myHandle: myHandle),
    );
  }
}
