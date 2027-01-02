import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/controls.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../kept/kept_bar.dart';
import '../../feed/presentation/activity_list.dart' show PagedCards;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, timeAgo;
import '../application/notifications_providers.dart';
import '../../../i18n/tr.dart';
import '../../../ui/net_picture.dart';

/// A bell with the unread count of this app's inbox.
class NotificationsBell extends ConsumerWidget {
  const NotificationsBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadCountProvider).value?.count ?? 0;
    return IconButton(
      tooltip: unread == 0
          ? tr('Notifications')
          : tr('Notifications, {unread} unread', {'unread': unread}),
      onPressed: () => context.push(Routes.notifications()),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
  }
}

/// This app's inbox (its hobby's notifications and general ones), or one hobby's.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({this.module, super.key});

  final ModuleEnum? module;

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  InboxPart _part = InboxPart.all;

  static String _label(InboxPart part) => switch (part) {
    InboxPart.all => tr('All'),
    InboxPart.unread => tr('Unread'),
    InboxPart.live => tr('Live'),
    InboxPart.published => tr('New creations'),
    InboxPart.comments => tr('Comments'),
    InboxPart.reactions => tr('Likes and stickers'),
    InboxPart.followers => tr('New followers'),
  };

  @override
  Widget build(BuildContext context) {
    final module = widget.module;
    final inbox = notificationsProvider((module: module, part: _part));
    final page = ref.watch(inbox);
    final items = page.value?.items ?? const <Notification>[];
    final places = _placesOf(items);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Notifications')),
        actions: [
          IconButton(
            tooltip: tr('Mark all read'),
            onPressed: () => runAction(
              context,
              () => ref.read(notificationsActionsProvider).markAllRead(module),
            ),
            icon: const Icon(Icons.done_all_rounded),
          ),
          IconButton(
            tooltip: tr('Notification settings'),
            onPressed: () => context.push(Routes.notificationSettings),
            icon: const Icon(Icons.tune_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PagedCards<Notification>(
        page: page,
        header: [
          const KeptBar(),
          // Nothing to choose from in an inbox that's still empty.
          if (_part != InboxPart.all || items.isNotEmpty)
            FilterTabs(
              labels: [for (final part in InboxPart.values) _label(part)],
              selected: _part.index,
              onSelected: (index) => setState(() => _part = InboxPart.values[index]),
            ),
        ],
        gap: 0,
        emptyTitle: tr('Nothing new'),
        emptyBody: _part == InboxPart.all
            ? tr('Likes, collects, new followers and news from people you follow land here.')
            : null,
        onRefresh: () {
          ref.invalidate(unreadCountProvider);
          return ref.read(inbox.notifier).startOver();
        },
        onRetry: () => ref.invalidate(inbox),
        onLoadMore: () => ref.read(inbox.notifier).loadMore(),
        card: (context, notification) {
          final place = places[notification.id]!;
          final row = _NotificationRow(notification, first: place.first, last: place.last);
          if (!place.first) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
                child: Semantics(
                  header: true,
                  child: Text(
                    place.when.label,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              row,
            ],
          );
        },
      ),
    );
  }
}

/// How long ago, roughly: those of the same time are on one sheet.
enum _When {
  today,
  yesterday,
  week,
  earlier;

  static _When of(DateTime at) {
    final (now, then) = (DateTime.now(), at.toLocal());
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(then.year, then.month, then.day)).inDays;
    return switch (days) {
      < 1 => today,
      1 => yesterday,
      < 7 => week,
      _ => earlier,
    };
  }

  String get label => switch (this) {
    today => tr('Today'),
    yesterday => tr('Yesterday'),
    week => tr('Last 7 days'),
    earlier => tr('Earlier'),
  };
}

typedef _Place = ({_When when, bool first, bool last});

/// Where each is on its sheet, by its id.
Map<String, _Place> _placesOf(List<Notification> items) {
  final when = [for (final one in items) _When.of(one.createdAt)];
  return {
    for (final (index, one) in items.indexed)
      one.id: (
        when: when[index],
        first: index == 0 || when[index - 1] != when[index],
        last: index == items.length - 1 || when[index + 1] != when[index],
      ),
  };
}

/// Where a notification leads; null when there's nothing to open.
String? notificationRoute({
  required NotificationTypeEnum type,
  String? itemId,
  bool itemMine = false,
  bool itemPage = false,
  String? commentId,
  String? liveSessionId,
  String? actorHandle,
  String? month,
  String? tag,
}) => switch (type) {
  NotificationTypeEnumKnown(
    value: NotificationTypeEnumValue.commented ||
        NotificationTypeEnumValue.replied ||
        NotificationTypeEnumValue.mentioned ||
        NotificationTypeEnumValue.commentLiked,
  ) =>
    itemId == null
        ? null
        : commentId == null
        ? Routes.comments(itemId)
        : Routes.comment(itemId, commentId),
  NotificationTypeEnumKnown(value: NotificationTypeEnumValue.followed) =>
    actorHandle == null ? null : Routes.author(actorHandle),
  NotificationTypeEnumKnown(
    value: NotificationTypeEnumValue.followingWentLive ||
        NotificationTypeEnumValue.remindedLive ||
        NotificationTypeEnumValue.discoveredLive ||
        NotificationTypeEnumValue.invitedLive,
  ) =>
    liveSessionId == null ? null : Routes.liveSession(liveSessionId),
  NotificationTypeEnumKnown(
    value: NotificationTypeEnumValue.followingPlannedLive ||
        NotificationTypeEnumValue.plannedLiveOff ||
        NotificationTypeEnumValue.plannedLiveSoon,
  ) =>
    Routes.liveComing,
  NotificationTypeEnumKnown(
    value: NotificationTypeEnumValue.followingPublished || NotificationTypeEnumValue.invited,
  ) =>
    itemId == null ? null : Routes.feedItem(itemId),
  NotificationTypeEnumKnown(value: NotificationTypeEnumValue.askedIn) =>
    itemId == null ? null : Routes.guests(itemId),
  NotificationTypeEnumKnown(value: NotificationTypeEnumValue.monthBook) => Routes.bookOf(month),
  NotificationTypeEnumKnown(value: NotificationTypeEnumValue.thisWeek) =>
    tag == null ? Routes.tags : Routes.tag(tag),
  _ =>
    itemId == null ? null : (itemMine && !itemPage ? Routes.item(itemId) : Routes.feedItem(itemId)),
};

/// What it's about, small: a sign and the colour behind it.
(IconData, Color) _signOf(NotificationTypeEnum type) => switch (type) {
  NotificationTypeEnumKnown(:final value) => switch (value) {
    NotificationTypeEnumValue.liked => (Icons.favorite_rounded, AppTheme.rose),
    NotificationTypeEnumValue.collected => (Icons.bookmark_rounded, AppTheme.butter),
    NotificationTypeEnumValue.stickered => (Icons.emoji_emotions_rounded, AppTheme.peach),
    NotificationTypeEnumValue.followed => (Icons.person_add_alt_1_rounded, AppTheme.lilac),
    NotificationTypeEnumValue.commented => (Icons.chat_bubble_rounded, AppTheme.sage),
    NotificationTypeEnumValue.replied => (Icons.reply_rounded, AppTheme.sage),
    NotificationTypeEnumValue.mentioned => (Icons.alternate_email_rounded, AppTheme.lilac),
    NotificationTypeEnumValue.commentLiked => (Icons.favorite_rounded, AppTheme.rose),
    NotificationTypeEnumValue.takenDown => (Icons.shield_rounded, AppTheme.rose),
    NotificationTypeEnumValue.followingPublished => (Icons.auto_stories_rounded, AppTheme.sage),
    NotificationTypeEnumValue.followingWentLive ||
    NotificationTypeEnumValue.remindedLive ||
    NotificationTypeEnumValue.discoveredLive => (Icons.sensors_rounded, AppTheme.rose),
    NotificationTypeEnumValue.followingPlannedLive ||
    NotificationTypeEnumValue.plannedLiveOff ||
    NotificationTypeEnumValue.plannedLiveSoon => (Icons.event_rounded, AppTheme.butter),
    NotificationTypeEnumValue.invitedLive => (Icons.sensors_rounded, AppTheme.rose),
    NotificationTypeEnumValue.invited => (Icons.key_rounded, AppTheme.sage),
    NotificationTypeEnumValue.askedIn => (Icons.waving_hand_rounded, AppTheme.butter),
    NotificationTypeEnumValue.monthBook => (Icons.menu_book_rounded, AppTheme.peach),
    NotificationTypeEnumValue.thisWeek => (Icons.tag_rounded, AppTheme.lilac),
  },
  _ => (Icons.notifications_rounded, AppTheme.butter),
};

class _NotificationRow extends ConsumerWidget {
  const _NotificationRow(this.notification, {required this.first, required this.last});

  final Notification notification;

  /// On its sheet.
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final route = notificationRoute(
      type: notification.type,
      itemId: notification.itemId,
      itemMine: notification.itemMine,
      itemPage: notification.itemPage,
      commentId: notification.commentId,
      liveSessionId: notification.liveSessionId,
      actorHandle: notification.actorHandle,
      month: notification.month,
      tag: notification.tag,
    );
    const round = Radius.circular(24);
    final corners = BorderRadius.vertical(
      top: first ? round : Radius.zero,
      bottom: last ? round : Radius.zero,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: corners,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            if (!notification.read) {
              ref.read(notificationsActionsProvider).markRead([notification.id]).ignore();
            }
            if (route != null) await context.push(route);
          },
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, first ? 16 : 11, 14, last ? 16 : 11),
            child: Row(
              children: [
                _who(context),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        _sentence(),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        timeAgo(context, notification.createdAt),
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (notification.itemThumbnail case final url?) ...[
                  const SizedBox(width: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image(
                      image: pictureAt(context, url),
                      width: 50,
                      height: 50,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ],
                // Always as much room, so nothing moves when it's read.
                SizedBox(
                  width: 20,
                  child: notification.read
                      ? null
                      : Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Semantics(
                            label: tr('Unread'),
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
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

  /// Who did it in bold, wherever the language puts the name.
  TextSpan _sentence() {
    final text = notification.text;
    final name = notification.actorName ?? '';
    final at = name.isEmpty ? -1 : text.indexOf(name);
    if (at < 0) return TextSpan(text: text);
    return TextSpan(
      children: [
        TextSpan(text: text.substring(0, at)),
        TextSpan(
          text: name,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        TextSpan(text: text.substring(at + name.length)),
      ],
    );
  }

  Widget _who(BuildContext context) {
    final (icon, color) = _signOf(notification.type);
    final behind = color.of(context);
    // From snailog itself: only the sign.
    if (notification.actorName == null) {
      return Container(
        width: 46,
        height: 46,
        margin: const EdgeInsets.only(right: 4),
        decoration: BoxDecoration(color: behind, shape: BoxShape.circle),
        child: Icon(icon, color: AppTheme.ink, size: 24),
      );
    }
    return SizedBox(
      width: 50,
      height: 50,
      child: Stack(
        children: [
          AuthorAvatar(name: notification.actorName!, url: notification.actorAvatar, size: 46),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: behind,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  width: 2,
                ),
              ),
              child: Icon(icon, size: 13, color: AppTheme.ink),
            ),
          ),
        ],
      ),
    );
  }
}
