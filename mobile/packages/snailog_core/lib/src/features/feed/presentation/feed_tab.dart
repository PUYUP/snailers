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
import '../../kept/kept_bar.dart';
import '../../modules/presentation/module_scope.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationsBell;
import '../../../i18n/tr.dart';

/// The stream of creations from everyone, what's near me first, and the ones I collected.
class FeedTab extends ConsumerStatefulWidget {
  const FeedTab({super.key});

  @override
  ConsumerState<FeedTab> createState() => _FeedTabState();
}

class _FeedTabState extends ConsumerState<FeedTab> {
  FeedSegment _segment = FeedSegment.shared;
  FeedShow _show = FeedShow.all;

  /// What's shared: this hobby's only. Collected spans every hobby.
  FeedQuery get _query => (
    segment: _segment,
    author: null,
    tag: null,
    module: _segment == FeedSegment.shared ? ModuleScope.moduleOf(context) : null,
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
            title: tr('Feed'),
            actions: [
              const NotificationsBell(),
              IconButton(
                tooltip: tr('Search hashtags'),
                icon: const Icon(Icons.search),
                onPressed: () => context.push(Routes.tags),
              ),
            ],
          ),
          child: _list(
            myHandle: profile?.handle,
            header: [
              HeaderLayout.room,
              const KeptBar(),
              if (profile != null && profile.handle == null) const _HandleBanner(),
              Row(
                children: [
                  Expanded(
                    child: FilterTabs(
                      labels: [tr('For you'), tr('Collected')],
                      selected: _segment.index,
                      onSelected: (index) => setState(() {
                        _segment = FeedSegment.values[index];
                        if (_show case FeedShow.following || FeedShow.everywhere) {
                          _show = FeedShow.all;
                        }
                      }),
                    ),
                  ),
                  Padding(
                    // As far down as the tabs beside it.
                    padding: const EdgeInsets.only(top: 4, bottom: 8, right: 20),
                    child: _ShowOnly(
                      _show,
                      shared: _segment == FeedSegment.shared,
                      choices: [
                        FeedShow.all,
                        // Of what I collected they say nothing.
                        if (_segment == FeedSegment.shared) ...[
                          FeedShow.everywhere,
                          FeedShow.following,
                        ],
                        ...FeedShow.toChoose.skip(1),
                      ],
                      onSelected: (show) => setState(() => _show = show),
                    ),
                  ),
                ],
              ),
              if (_segment == FeedSegment.shared && _show == FeedShow.all) const MakersToFollow(),
            ],
            emptyTitle: switch (_segment) {
              FeedSegment.shared when _show == FeedShow.everywhere => tr('Nothing shared yet'),
              _ when _show != FeedShow.all => tr('None of these yet'),
              FeedSegment.shared => tr('Nothing shared yet'),
              FeedSegment.collected => tr('Nothing collected'),
            },
            emptyBody: switch (_segment) {
              _ when _show == FeedShow.following => tr(
                'Follow people and hashtags, and what they share shows here.',
              ),
              FeedSegment.shared => tr(
                'What people make and share, and when they go live, shows here.',
              ),
              FeedSegment.collected => tr('Tap the bookmark on a creation to keep it here.'),
            },
          ),
        ),
      ),
    );
  }

  /// For you is this hobby's activity stream; what I collected or follow is a list.
  Widget _list({
    required String? myHandle,
    required List<Widget> header,
    required String emptyTitle,
    required String emptyBody,
  }) => _segment == FeedSegment.shared && _show != FeedShow.following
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
  const _ShowOnly(
    this.show, {
    required this.choices,
    required this.shared,
    required this.onSelected,
  });

  final FeedShow show;
  final List<FeedShow> choices;

  /// Whether it's about what's shared, and not about what I collected.
  final bool shared;
  final ValueChanged<FeedShow> onSelected;

  static String _named(FeedShow show) => switch (show) {
    FeedShow.live => tr('Live'),
    FeedShow.creation => tr('Paper journal'),
    FeedShow.page => tr('Digital journal'),
    FeedShow.following => tr('Following'),
    FeedShow.everywhere => tr('All countries'),
    _ => tr('All'),
  };

  /// Why what comes first does.
  static String? _order(FeedShow show) => switch (show) {
    FeedShow.all => tr('Your country first'),
    FeedShow.everywhere || FeedShow.following => tr('Newest first'),
    _ => null,
  };

  static IconData _icon(FeedShow show) => switch (show) {
    FeedShow.live => Icons.radio_button_checked,
    FeedShow.creation => Icons.auto_stories_rounded,
    FeedShow.page => Icons.draw_rounded,
    FeedShow.following => Icons.favorite_border_rounded,
    FeedShow.everywhere => Icons.public_rounded,
    _ => Icons.dynamic_feed_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final on = show != FeedShow.all;
    // On a narrow phone only its icon, the one on the cards, so the tabs keep their room.
    final short = MediaQuery.sizeOf(context).width < 400;
    final ink = on ? colors.onPrimaryContainer : colors.onSurfaceVariant;
    return PopupMenuButton<FeedShow>(
      key: const Key('feed-show'),
      tooltip: tr('What to show'),
      initialValue: show,
      onSelected: onSelected,
      position: PopupMenuPosition.under,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      itemBuilder: (_) => [
        for (final one in choices)
          PopupMenuItem(
            value: one,
            child: Row(
              spacing: 12,
              children: [
                Icon(_icon(one), size: 20),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_named(one)),
                      if (shared)
                        if (_order(one) case final order?)
                          Text(
                            order,
                            style: theme.textTheme.bodySmall!.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: on ? colors.primaryContainer : null,
          shape: StadiumBorder(
            side: BorderSide(color: on ? colors.primaryContainer : colors.outlineVariant),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (short)
                  Icon(
                    on ? _icon(show) : Icons.tune_rounded,
                    size: 20,
                    color: ink,
                    semanticLabel: _named(show),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 124),
                    child: Text(
                      _named(show),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall!.copyWith(fontSize: 16, color: ink),
                    ),
                  ),
                Icon(Icons.arrow_drop_down_rounded, color: ink),
              ],
            ),
          ),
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
      onRefresh: () => ref.read(feedProvider(query).notifier).startOver(),
      onRetry: () => ref.invalidate(feedProvider(query)),
      onLoadMore: () => ref.read(feedProvider(query).notifier).loadMore(),
      card: (context, item) => FeedCard(key: ValueKey(item.id), item: item, myHandle: myHandle),
    );
  }
}
