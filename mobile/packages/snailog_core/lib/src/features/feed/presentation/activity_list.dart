import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../ui/responsive.dart';
import '../../collection/application/collection_providers.dart' show Paged;
import '../../collection/presentation/collection_widgets.dart';
import '../../live/presentation/live_tab.dart' show duration;
import '../../drawer/drawer_news.dart';
import '../application/feed_providers.dart';
import 'feed_card.dart';
import '../../../i18n/tr.dart';

/// A paged list of cards under some header widgets: the shell shared by a hobby's
/// activity stream and the lists of creations (collected, #hashtag, an author's).
class PagedCards<T> extends StatelessWidget {
  const PagedCards({
    required this.page,
    required this.header,
    required this.emptyTitle,
    required this.onRefresh,
    required this.onRetry,
    required this.onLoadMore,
    required this.card,
    this.emptyBody,
    this.gap = 8,
    super.key,
  });

  final AsyncValue<Paged<T>> page;
  final List<Widget> header;
  final String emptyTitle;
  final String? emptyBody;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final VoidCallback onLoadMore;

  /// Above and below each card.
  final double gap;

  /// The card for one row, or null to leave it out (a kind this build doesn't know).
  final Widget? Function(BuildContext context, T row) card;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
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
            AsyncData(:final value) => [_cards(value)],
            _ => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: AsyncSection(
                  value: page,
                  onRetry: onRetry,
                  builder: (_) => const SizedBox.shrink(),
                ),
              ),
            ],
          },
        ],
      ),
    );
  }

  Widget _cards(Paged<T> value) => SliverList.builder(
    itemCount: value.items.length + (value.hasMore ? 1 : 0),
    itemBuilder: (context, index) {
      if (index == value.items.length) {
        WidgetsBinding.instance.addPostFrameCallback((_) => onLoadMore());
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
      final card = this.card(context, value.items[index]);
      return card == null
          ? const SizedBox.shrink()
          : Padding(
              padding: EdgeInsets.symmetric(vertical: gap),
              child: ReadableWidth(max: 680, child: card),
            );
    },
  );
}

/// A hobby's feed: its slice of the shared activity stream.
class ActivityList extends ConsumerWidget {
  const ActivityList({
    required this.query,
    required this.header,
    required this.emptyTitle,
    this.emptyBody,
    this.myHandle,
    super.key,
  });

  final ActivityQuery query;
  final List<Widget> header;
  final String emptyTitle;
  final String? emptyBody;
  final String? myHandle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PagedCards<Activity>(
      page: ref.watch(activityProvider(query)),
      header: header,
      emptyTitle: emptyTitle,
      emptyBody: emptyBody,
      onRefresh: () => ref.refresh(activityProvider(query).future),
      onRetry: () => ref.invalidate(activityProvider(query)),
      onLoadMore: () => ref.read(activityProvider(query).notifier).loadMore(),
      card: (context, activity) => switch (activity.type) {
        ActivityTypeEnumKnown(value: ActivityTypeEnumValue.published) => FeedCard(
          key: ValueKey(activity.id),
          item: activity.creation,
          myHandle: myHandle,
        ),
        ActivityTypeEnumKnown(value: ActivityTypeEnumValue.finishedLive) => Column(
          key: ValueKey(activity.id),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _MadeLive(seconds: activity.liveSeconds),
            FeedCard(item: activity.creation, myHandle: myHandle),
          ],
        ),
        ActivityTypeEnumKnown(value: ActivityTypeEnumValue.wentLive) => LiveActivityCard(
          key: ValueKey(activity.id),
          activity: activity,
        ),
        ActivityTypeEnumKnown(value: ActivityTypeEnumValue.showed) =>
          activity.shown.isEmpty
              ? null
              : DrawerNews(key: ValueKey(activity.id), activity: activity),
        ActivityTypeEnumUnknown() => null,
      },
    );
  }
}

/// "Made live", and how long it took at the right: above a creation that was published by finishing a live session.
class _MadeLive extends StatelessWidget {
  const _MadeLive({required this.seconds});

  /// How long the session took.
  final int? seconds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 8),
      child: Row(
        children: [
          Icon(Icons.radio_button_checked, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tr('Made live'), style: theme.textTheme.titleSmall?.copyWith(color: color)),
          ),
          if (seconds case final seconds?) ...[
            Icon(Icons.schedule, size: 16, color: color),
            const SizedBox(width: 6),
            Text(
              duration(Duration(seconds: seconds)),
              semanticsLabel: tr('took {duration}', {
                'duration': duration(Duration(seconds: seconds)),
              }),
              style: theme.textTheme.titleSmall?.copyWith(color: color),
            ),
          ],
        ],
      ),
    );
  }
}

/// Someone went live: who, what they're making, and whether it's still going.
class LiveActivityCard extends StatelessWidget {
  const LiveActivityCard({required this.activity, super.key});

  final Activity activity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final session = activity.liveSessionId;
    final live = activity.isLive;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: session == null ? null : () => context.push(Routes.liveSession(session)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                AuthorAvatar(name: activity.actor.name, url: activity.actor.avatar, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: activity.actor.name,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(text: live ? tr(' is live') : tr(' went live')),
                          ],
                        ),
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        activity.creation.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        [
                          if (live && activity.liveStatus.isNotEmpty) activity.liveStatus,
                          if (!live) tr('ended'),
                          timeAgo(context, activity.occurredAt),
                        ].join('  ·  '),
                        maxLines: 2,
                        style: muted,
                      ),
                    ],
                  ),
                ),
                if (live) ...[
                  const SizedBox(width: 8),
                  Chip(
                    avatar: Icon(Icons.radio_button_checked, size: 14, color: colors.primary),
                    label: Text(tr('Watch')),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
