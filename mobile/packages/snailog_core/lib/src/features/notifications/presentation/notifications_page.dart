import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../feed/presentation/activity_list.dart' show PagedCards;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, timeAgo;
import '../application/notifications_providers.dart';
import '../../../i18n/tr.dart';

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
class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({this.module, super.key});

  final ModuleEnum? module;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
        ],
      ),
      body: PagedCards<Notification>(
        page: ref.watch(notificationsProvider(module)),
        header: const [],
        emptyTitle: tr('Nothing new'),
        emptyBody: tr('Likes, collects, new followers and news from people you follow land here.'),
        onRefresh: () {
          ref.invalidate(unreadCountProvider);
          return ref.refresh(notificationsProvider(module).future);
        },
        onRetry: () => ref.invalidate(notificationsProvider(module)),
        onLoadMore: () => ref.read(notificationsProvider(module).notifier).loadMore(),
        card: (context, notification) => _NotificationTile(notification: notification),
      ),
    );
  }
}

/// Where a notification leads; null when there's nothing to open.
String? notificationRoute({
  required NotificationTypeEnum type,
  String? itemId,
  bool itemMine = false,
  String? liveSessionId,
  String? actorHandle,
}) => switch (type) {
  NotificationTypeEnumKnown(value: NotificationTypeEnumValue.followed) =>
    actorHandle == null ? null : Routes.author(actorHandle),
  NotificationTypeEnumKnown(
    value: NotificationTypeEnumValue.followingWentLive ||
        NotificationTypeEnumValue.remindedLive ||
        NotificationTypeEnumValue.discoveredLive,
  ) =>
    liveSessionId == null ? null : Routes.liveSession(liveSessionId),
  NotificationTypeEnumKnown(
    value: NotificationTypeEnumValue.followingPlannedLive ||
        NotificationTypeEnumValue.plannedLiveOff ||
        NotificationTypeEnumValue.plannedLiveSoon,
  ) =>
    Routes.liveComing,
  NotificationTypeEnumKnown(value: NotificationTypeEnumValue.followingPublished) =>
    itemId == null ? null : Routes.feedItem(itemId),
  _ => itemId == null ? null : (itemMine ? Routes.item(itemId) : Routes.feedItem(itemId)),
};

class _NotificationTile extends ConsumerWidget {
  const _NotificationTile({required this.notification});

  final Notification notification;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final route = notificationRoute(
      type: notification.type,
      itemId: notification.itemId,
      itemMine: notification.itemMine,
      liveSessionId: notification.liveSessionId,
      actorHandle: notification.actorHandle,
    );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      tileColor: notification.read ? null : colors.secondaryContainer.withValues(alpha: 0.45),
      leading: notification.actorName == null
          ? CircleAvatar(
              backgroundColor: colors.surfaceContainerLow,
              child: Icon(Icons.shield_outlined, color: colors.onSurfaceVariant),
            )
          : AuthorAvatar(name: notification.actorName!, url: notification.actorAvatar, size: 40),
      title: Text(
        notification.text,
        style: notification.read ? null : const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(timeAgo(context, notification.createdAt)),
      onTap: () async {
        if (!notification.read) {
          ref.read(notificationsActionsProvider).markRead([notification.id]).ignore();
        }
        if (route != null) await context.push(route);
      },
    );
  }
}
