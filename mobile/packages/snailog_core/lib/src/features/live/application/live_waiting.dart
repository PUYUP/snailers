import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../kept/errand_rules.dart';
import '../../kept/kept_collection.dart';
import '../../kept/kept_rules.dart' show KeptRules;
import '../../kept/kept_store.dart' show KeptAct;
import '../../sound/sound_piece.dart' show aboutLive;
import '../../video/video_piece.dart';
import '../../video/videos.dart';
import 'live_outbox.dart';
import 'outbox_store.dart';

/// [session] with what its maker added and took back on this phone, whether the server has heard
/// of it or not: the photos, notes and videos that are still here, and the materials used
/// meanwhile. [videos] are those that were recorded on this phone, and [sent] what the server has
/// since [session] was read.
LiveSessionDetail withWhatWaits(
  LiveSessionDetail session, {
  required List<PendingMoment> moments,
  required List<KeptAct> acts,
  List<VideoTake> videos = const [],
  List<PendingMoment> sent = const [],
}) {
  final known = {for (final entry in session.timeline) entry.id: entry}, gone = <String>{};
  // A video grows: what's here is newer than what the server has of it.
  final here = <String, TimelineEntry>{};
  for (final moment in moments) {
    if (moment.sessionId != session.id) continue;
    if (moment.video != null || !known.containsKey(moment.id)) {
      here[moment.id] = _ofMoment(moment, known[moment.id]);
    }
  }
  for (final moment in sent) {
    if (moment.sessionId == session.id && !known.containsKey(moment.id)) {
      here[moment.id] ??= _ofMoment(moment);
    }
  }
  for (final video in videos) {
    final there = known[video.id];
    // The server may not know its parts, from an app of before.
    if (there == null || !there.videoGoing && there.videoParts.isEmpty) {
      here[video.id] ??= _ofVideo(video, there);
    }
  }
  for (final act in acts) {
    if (!act.waiting) continue;
    switch (ErrandRules.way(act.path)) {
      case ['collection', 'usages'] when act.body['creation'] == session.creationId:
        final use = _ofUse(act);
        if (!known.containsKey(use.id)) here[use.id] = use;
      case ['collection', 'usages', final id, 'reverse']:
        gone.add(id);
    }
  }
  if (here.isEmpty && !known.keys.any(gone.contains)) return session;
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
      for (final entry in {...known, ...here}.values)
        if (!gone.contains(entry.id)) entry,
    ]..sort((a, b) => a.at.compareTo(b.at)),
    isFollowing: session.isFollowing,
    visibility: session.visibility,
    shareUrl: session.shareUrl,
    asking: session.asking,
    additionalProperties: session.additionalProperties,
  );
}

TimelineEntry _ofMoment(PendingMoment moment, [TimelineEntry? known]) {
  final photo = moment.photoName == null
      ? known?.image
      : KeptRules.addressOf(moment.id, small: false);
  return TimelineEntry(
    id: moment.id,
    kind: TimelineKindEnum.update,
    at: moment.at.toUtc(),
    note: moment.note ?? '',
    image: photo,
    thumbnail: photo,
    aspectRatio: known?.aspectRatio,
    videoMs: moment.video?.ms,
    videoHeard: moment.video?.heard ?? false,
    videoGoing: moment.video?.going ?? false,
    videoParts: moment.video?.parts ?? const [],
    materialName: null,
    materialKind: null,
    partName: null,
    quantity: null,
  );
}

TimelineEntry _ofVideo(VideoTake video, [TimelineEntry? known]) => TimelineEntry(
  id: video.id,
  kind: TimelineKindEnum.update,
  at: video.at.toUtc(),
  note: '',
  image: known?.image,
  thumbnail: known?.thumbnail,
  aspectRatio: known?.aspectRatio,
  videoMs: video.ms,
  videoHeard: video.heard,
  videoGoing: false,
  videoParts: video.parts,
  materialName: null,
  materialKind: null,
  partName: null,
  quantity: null,
);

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
    videoMs: null,
    videoHeard: false,
    videoGoing: false,
    videoParts: const [],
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
          sent: watch(liveOutboxProvider.select((now) => now.sent)),
          videos: watch(videosOfProvider(aboutLive(session.id))),
        );
}
