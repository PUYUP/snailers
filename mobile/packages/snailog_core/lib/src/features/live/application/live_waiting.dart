import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../kept/errand_rules.dart';
import '../../kept/kept_collection.dart';
import '../../kept/kept_rules.dart' show KeptRules;
import '../../kept/kept_store.dart' show KeptAct;
import 'live_outbox.dart';
import 'outbox_store.dart';

/// [session] with what its maker added and took back on this phone, whether the server has heard
/// of it or not: the photos and notes that are still here, and the materials used meanwhile.
LiveSessionDetail withWhatWaits(
  LiveSessionDetail session, {
  required List<PendingMoment> moments,
  required List<KeptAct> acts,
}) {
  final known = {for (final entry in session.timeline) entry.id}, gone = <String>{};
  final added = <TimelineEntry>[
    for (final moment in moments)
      if (moment.sessionId == session.id && !known.contains(moment.id)) _ofMoment(moment),
  ];
  for (final act in acts) {
    if (!act.waiting) continue;
    switch (ErrandRules.way(act.path)) {
      case ['collection', 'usages'] when act.body['creation'] == session.creationId:
        if (!known.contains(act.body['id'])) added.add(_ofUse(act));
      case ['collection', 'usages', final id, 'reverse']:
        gone.add(id);
    }
  }
  if (added.isEmpty && !known.any(gone.contains)) return session;
  return LiveSessionDetail(
    id: session.id,
    author: session.author,
    creationId: session.creationId,
    module: session.module,
    name: session.name,
    sensitive: session.sensitive,
    pack: session.pack,
    status: session.status,
    startedAt: session.startedAt,
    endedAt: session.endedAt,
    finished: session.finished,
    isLive: session.isLive,
    watching: session.watching,
    mine: session.mine,
    cover: session.cover,
    photos: session.photos,
    materialsUsed: session.materialsUsed,
    materialPhotos: session.materialPhotos,
    timeline: [
      for (final entry in [...session.timeline, ...added])
        if (!gone.contains(entry.id)) entry,
    ]..sort((a, b) => a.at.compareTo(b.at)),
    isFollowing: session.isFollowing,
    visibility: session.visibility,
    additionalProperties: session.additionalProperties,
  );
}

TimelineEntry _ofMoment(PendingMoment moment) {
  final photo = moment.photoName == null ? null : KeptRules.addressOf(moment.id, small: false);
  return TimelineEntry(
    id: moment.id,
    kind: TimelineKindEnum.update,
    at: moment.at.toUtc(),
    note: moment.note ?? '',
    image: photo,
    thumbnail: photo,
    aspectRatio: null,
    materialName: null,
    materialKind: null,
    partName: null,
    quantity: null,
  );
}

TimelineEntry _ofUse(KeptAct act) {
  final quantity = act.body['quantity'] as int?;
  return TimelineEntry(
    id: act.body['id']! as String,
    kind: TimelineKindEnum.material,
    at: act.at.toUtc(),
    note: '',
    image: null,
    thumbnail: null,
    aspectRatio: null,
    materialName: act.items[act.body['material']],
    materialKind: quantity == null ? 'durable' : 'consumable',
    partName: (act.event?['payload'] as Map?)?['part'] as String?,
    quantity: quantity,
  );
}

extension LiveNow on WidgetRef {
  /// [session] as it is right now, for its maker ([withWhatWaits]).
  LiveSessionDetail asItIs(LiveSessionDetail session) => !session.mine
      ? session
      : withWhatWaits(
          session,
          moments: watch(liveOutboxProvider.select((now) => now.waiting)),
          acts: watch(keptProvider.select((now) => now.acts)),
        );
}
