import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../canvas/journal_sync.dart';
import '../collection/application/collection_providers.dart' show refreshCollection;
import '../drawer/drawer_providers.dart';
import '../feed/application/feed_providers.dart';
import '../live/application/live_outbox.dart';
import '../live/application/live_providers.dart';
import '../notifications/application/notifications_providers.dart';
import '../people/people_providers.dart';
import '../safety/safety_providers.dart' show blockedProvider;
import 'errand.dart';
import 'errand_rules.dart';
import 'kept_collection.dart';

/// What was done without a connection was shown as done. Once the server has said something to
/// it the pages about it look again: for what only the server knows, or because it didn't take
/// it. Conversations follow by themselves.
final errandEchoProvider = Provider<void>((ref) {
  final kept = ref.read(keptProvider.notifier);
  // While the last of them are still being told, pages go by what the phone keeps: asking then
  // would only bring that again.
  final later = <Heard>[];
  void echo() {
    if (ref.read(keptProvider).offline) return;
    final all = [...later];
    later.clear();
    for (final one in all) {
      _echo(ref, one);
    }
  }

  final heard = kept.heard.listen((heard) {
    if (heard.how == HeardHow.letGo) return _echo(ref, heard);
    later.add(heard);
    echo();
  });
  ref.onDispose(heard.cancel);

  // Something that waited for these to get there first can go now ([errandGateProvider]).
  void goOn() {
    if (ref.read(keptProvider).waiting > 0) unawaited(kept.now());
  }

  ref
    ..listen(keptProvider.select((now) => now.offline), (_, _) => echo())
    ..listen(liveOutboxProvider.select((now) => now.waiting.isEmpty), (_, sent) {
      if (sent) goOn();
    })
    ..listen(journalSyncProvider, (_, now) {
      if (now == JournalKept.saved) goOn();
    });
});

void _echo(Ref ref, Heard heard) {
  final (:act, :how, :answer) = heard;
  final way = ErrandRules.way(act.path), told = how == HeardHow.told;
  switch (act.errand?.kind) {
    // Shown as they are now, and counted by the server when it's asked again.
    case ErrandKind.like || ErrandKind.collect || ErrandKind.sticker:
      if (told) return;
      ref.read(reactionsNowProvider.notifier).forget(way[1]);
      ref
        ..invalidate(feedItemProvider(way[1]))
        ..invalidate(feedProvider)
        ..invalidate(activityProvider);
    case ErrandKind.uninteresting || ErrandKind.report || ErrandKind.whoComments:
      if (!told) _all(ref);
    case ErrandKind.follow || ErrandKind.bell:
      ref.invalidate(authorProvider);
    case ErrandKind.tag:
      ref
        ..invalidate(tagProvider)
        ..invalidate(followedTagsProvider);
    case ErrandKind.block:
      ref.invalidate(blockedProvider);
      _all(ref);
    case ErrandKind.wish:
      ref.invalidate(drawerItemProvider);
      refreshCollection(ref);
    case ErrandKind.drawer:
      ref
        ..invalidate(drawerProvider)
        ..invalidate(drawerItemProvider)
        ..invalidate(authorProvider);
    case ErrandKind.profile || ErrandKind.face:
      ref.invalidate(myProfileProvider);
      _all(ref);
    case ErrandKind.read:
      if (!told) ref.read(notificationsActionsProvider).refresh();
    case ErrandKind.rings:
      if (!told) ref.invalidate(notificationSettingsProvider);
    case ErrandKind.writing:
      ref.invalidate(writingReminderProvider); // when it rings next
    case ErrandKind.planned || ErrandKind.remind:
      ref.invalidate(plannedLivesProvider);
    case ErrandKind.live ||
        ErrandKind.moment ||
        ErrandKind.finish ||
        ErrandKind.cancel ||
        ErrandKind.cover:
      final creation = answer is Map ? answer['creation_id'] as String? : null;
      ref.read(liveActionsProvider).refresh(way[1], creationId: creation);
      ref.invalidate(feedProvider);
    case ErrandKind.show:
      ref.invalidate(authorProvider);
    case ErrandKind.guests:
      ref.invalidate(guestsProvider);
    case ErrandKind.circle:
      ref
        ..invalidate(circlesProvider)
        ..invalidate(circleProvider);
    case ErrandKind.ask:
      ref.invalidate(doorProvider);
    case ErrandKind.comment ||
        ErrandKind.changed ||
        ErrandKind.gone ||
        ErrandKind.hidden ||
        ErrandKind.pin ||
        null:
      break;
  }
}

/// Wherever people and what they made are shown.
void _all(Ref ref) => ref
  ..invalidate(feedProvider)
  ..invalidate(feedItemProvider)
  ..invalidate(activityProvider)
  ..invalidate(authorProvider);
