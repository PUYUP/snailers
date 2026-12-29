import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../../core/paged.dart';

final notificationsApiProvider = Provider<NotificationsClient>(
  (ref) => ref.watch(snailogApiProvider).notifications,
);

/// Unread notifications: in all (home's bell) and per hobby (each hobby's bell).
final unreadCountProvider = FutureProvider.autoDispose<UnreadCount>(
  (ref) => ref.watch(notificationsApiProvider).notificationsUnreadCountRetrieve(),
);

/// Unread count for one hobby's bell, or for home's (null).
int unreadIn(UnreadCount counts, ModuleEnum? module) => module == null
    ? counts.count
    : counts.modules.where((row) => row.module == module).fold(0, (sum, row) => sum + row.count);

/// What of an inbox is shown.
enum InboxPart {
  all,
  unread,
  live,
  published,
  reactions,
  followers;

  NotificationsListAbout? get _about => switch (this) {
    all || unread => null,
    live => NotificationsListAbout.live,
    published => NotificationsListAbout.published,
    reactions => NotificationsListAbout.reactions,
    followers => NotificationsListAbout.followers,
  };
}

/// An inbox: home's (every notification) or one hobby's.
typedef InboxQuery = ({ModuleEnum? module, InboxPart part});

class NotificationsController extends PagedController<Notification> {
  NotificationsController(this.query);

  final InboxQuery query;

  @override
  int get pageSize => 25;

  @override
  Future<(List<Notification>, String?)> fetchPage(String? cursor, int size) async {
    final page = await ref
        .read(notificationsApiProvider)
        .notificationsList(
          cursor: cursor,
          pageSize: size,
          about: query.part._about,
          unread: query.part == InboxPart.unread ? true : null,
          module: switch (query.module) {
            null => null,
            final module => NotificationsListModule.fromJson(module.toJson()),
          },
        );
    return (page.results, page.next);
  }
}

final notificationsProvider = AsyncNotifierProvider.autoDispose
    .family<NotificationsController, Paged<Notification>, InboxQuery>(NotificationsController.new);

/// Which news makes the phone ring.
class NotificationSettingsController extends AsyncNotifier<NotificationSettings> {
  NotificationsClient get _api => ref.read(notificationsApiProvider);

  @override
  Future<NotificationSettings> build() =>
      ref.watch(notificationsApiProvider).notificationsSettingsRetrieve();

  /// Turned at once, and back when the server couldn't be told.
  Future<void> change(PatchedNotificationSettingsRequest changes) async {
    final before = state.requireValue;
    state = AsyncData(NotificationSettings.fromJson({...before.toJson(), ...changes.toJson()}));
    try {
      await _api.notificationsSettingsPartialUpdate(body: changes);
    } on Object {
      if (ref.mounted) ref.invalidateSelf();
      rethrow;
    }
  }
}

final notificationSettingsProvider =
    AsyncNotifierProvider.autoDispose<NotificationSettingsController, NotificationSettings>(
      NotificationSettingsController.new,
    );

class NotificationsActions {
  NotificationsActions(this._ref);

  final Ref _ref;

  NotificationsClient get _api => _ref.read(notificationsApiProvider);

  Future<void> markRead(List<String> ids) async {
    await _api.notificationsReadCreate(body: MarkReadRequest(ids: ids));
    refresh();
  }

  /// Every unread one in this inbox: home's (null) or a hobby's.
  Future<void> markAllRead(ModuleEnum? module) async {
    await _api.notificationsReadCreate(body: MarkReadRequest(module: module));
    refresh();
  }

  /// Something new arrived (a push) or was read: reload the bells and inboxes.
  void refresh() => _ref
    ..invalidate(unreadCountProvider)
    ..invalidate(notificationsProvider);
}

final notificationsActionsProvider = Provider<NotificationsActions>(NotificationsActions.new);
