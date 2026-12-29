import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../../core/paged.dart';
import '../../../core/phone.dart';
import '../../kept/errand.dart';
import '../../kept/kept_collection.dart';
import 'push_line.dart';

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
  comments,
  reactions,
  followers;

  NotificationsListAbout? get _about => switch (this) {
    all || unread => null,
    live => NotificationsListAbout.live,
    published => NotificationsListAbout.published,
    comments => NotificationsListAbout.comments,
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

  /// Turned at once, and back when the server doesn't take it. Without a connection it hears of
  /// it later.
  Future<void> change(PatchedNotificationSettingsRequest changes) async {
    final before = state.requireValue;
    state = AsyncData(NotificationSettings.fromJson({...before.toJson(), ...changes.toJson()}));
    try {
      await ref
          .read(keptProvider.notifier)
          .errand(
            const Errand(ErrandKind.rings),
            () => _api.notificationsSettingsPartialUpdate(body: changes),
          );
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

/// "Time to write", at an hour of their own.
class WritingReminderController extends AsyncNotifier<WritingReminder> {
  /// As the server has it.
  late WritingReminder _kept;
  Future<void>? _telling;

  @override
  Future<WritingReminder> build() async =>
      _kept = await ref.watch(notificationsApiProvider).notificationsWritingRetrieve();

  /// Shown at once, and back when the server doesn't take it. Without a connection it hears of
  /// it later, and rings at that hour from then on.
  Future<void> choose({bool? enabled, String? time, List<int>? days, bool? unlessWritten}) async {
    final before = state.requireValue;
    final wanted = WritingReminder(
      enabled: enabled ?? before.enabled,
      time: time ?? before.time,
      days: days ?? before.days,
      unlessWritten: unlessWritten ?? before.unlessWritten,
      nextAt: null, // the server tells
    );
    state = AsyncData(wanted);
    // One after the other, so that the last one counts; also when the page is left.
    final (earlier, told, here) = (_telling, Completer<void>(), ref.keepAlive());
    _telling = told.future;
    try {
      await earlier;
      if (!identical(state.value, wanted)) return;
      final (api, zone) = (
        ref.read(notificationsApiProvider),
        await ref.read(phoneProvider).zone(),
      );
      final heard = await ref
          .read(keptProvider.notifier)
          .errand(
            const Errand(ErrandKind.writing),
            () => api.notificationsWritingUpdate(
              body: ChooseWritingReminderRequest(
                enabled: wanted.enabled,
                time: wanted.time,
                days: wanted.days,
                unlessWritten: wanted.unlessWritten,
                zone: zone,
                utcOffset: DateTime.now().timeZoneOffset.inMinutes,
              ),
            ),
          );
      _kept = heard ?? wanted;
      // Not over what was chosen since.
      if (identical(state.value, wanted)) state = AsyncData(_kept);
    } on Object {
      if (identical(state.value, wanted)) state = AsyncData(_kept);
      rethrow;
    } finally {
      told.complete();
      here.close();
    }
  }
}

final writingReminderProvider =
    AsyncNotifierProvider.autoDispose<WritingReminderController, WritingReminder>(
      WritingReminderController.new,
    );

/// Whether this phone lets the app ring at all. Where it can't (the web) nothing is said of it.
final mayRingProvider = FutureProvider.autoDispose<bool>((ref) async {
  final line = ref.watch(pushLineProvider);
  if (line == null) return true;
  await line.open();
  return line.mayRing();
});

class NotificationsActions {
  NotificationsActions(this._ref);

  final Ref _ref;

  NotificationsClient get _api => _ref.read(notificationsApiProvider);

  Future<void> markRead(List<String> ids) => _read(MarkReadRequest(ids: ids));

  /// Every unread one in this inbox: home's (null) or a hobby's.
  Future<void> markAllRead(ModuleEnum? module) => _read(MarkReadRequest(module: module));

  Future<void> _read(MarkReadRequest which) async {
    await _ref
        .read(keptProvider.notifier)
        .errand(const Errand(ErrandKind.read), () => _api.notificationsReadCreate(body: which));
    refresh();
  }

  /// Something new arrived (a push) or was read: reload the bells and inboxes.
  void refresh() => _ref
    ..invalidate(unreadCountProvider)
    ..invalidate(notificationsProvider);
}

final notificationsActionsProvider = Provider<NotificationsActions>(NotificationsActions.new);
