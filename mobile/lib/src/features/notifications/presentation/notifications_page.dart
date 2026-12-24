import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../feed/presentation/activity_list.dart' show PagedCards;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, timeAgo;
import '../../modules/hobbies.dart';
import '../../modules/presentation/module_scope.dart';
import '../application/notifications_providers.dart';

/// A bell with the unread count: home's (every notification) or the current hobby's.
class NotificationsBell extends ConsumerWidget {
  const NotificationsBell({this.home = false, super.key});

  /// Home's bell, even inside a hobby's scope.
  final bool home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final module = home ? null : ModuleScope.moduleOf(context);
    final counts = ref.watch(unreadCountProvider).value;
    final unread = counts == null ? 0 : unreadIn(counts, module);
    return IconButton(
      tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread unread',
      onPressed: () => context.push(Routes.notifications(module)),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
  }
}

/// An inbox: home's (every hobby, each notice labelled) or one hobby's.
class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({this.module, super.key});

  final ModuleEnum? module;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hobby = module == null ? null : hobbyOf(module!);
    return Scaffold(
      appBar: AppBar(
        title: Text(hobby == null ? 'Notifications' : '${hobby.label} notifications'),
        actions: [
          TextButton(
            onPressed: () => runAction(
              context,
              () => ref.read(notificationsActionsProvider).markAllRead(module),
            ),
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: PagedCards<Notification>(
        page: ref.watch(notificationsProvider(module)),
        header: const [],
        emptyTitle: 'Nothing new',
        emptyBody: 'Likes, collects, new followers and news from people you follow land here.',
        onRefresh: () {
          ref.invalidate(unreadCountProvider);
          return ref.refresh(notificationsProvider(module).future);
        },
        onRetry: () => ref.invalidate(notificationsProvider(module)),
        onLoadMore: () => ref.read(notificationsProvider(module).notifier).loadMore(),
        card: (context, notification) =>
            _NotificationTile(notification: notification, showHobby: module == null),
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
  NotificationTypeEnumKnown(value: NotificationTypeEnumValue.followingWentLive) =>
    liveSessionId == null ? null : Routes.liveSession(liveSessionId),
  NotificationTypeEnumKnown(value: NotificationTypeEnumValue.followingPublished) =>
    itemId == null ? null : Routes.feedItem(itemId),
  _ => itemId == null ? null : (itemMine ? Routes.item(itemId) : Routes.feedItem(itemId)),
};

class _NotificationTile extends ConsumerWidget {
  const _NotificationTile({required this.notification, required this.showHobby});

  final Notification notification;
  final bool showHobby;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hobby = switch (notification.module) {
      null => null,
      final slug => hobbyOf(ModuleEnum.fromJson(slug)),
    };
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
      subtitle: Text(
        [
          timeAgo(context, notification.createdAt),
          if (showHobby && hobby != null) hobby.label,
        ].join('  ·  '),
      ),
      onTap: () async {
        if (!notification.read) {
          ref.read(notificationsActionsProvider).markRead([notification.id]).ignore();
        }
        if (route != null) await context.push(route);
      },
    );
  }
}
