import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../canvas/journal_stock.dart' show journalStockProvider;
import '../live/application/live_outbox.dart';
import '../sound/cloud/cloud.dart' show cloudUnsentProvider;
import '../sound/share/sharing.dart' show sharesUnsentProvider;
import '../sound/two/passing.dart';
import '../video/cloud/video_cloud.dart' show videoCloudUnsentProvider;
import 'kept_collection.dart';

/// Everything that was done or made on this phone and that the server doesn't have yet,
/// whichever way it goes: the collection and what's done with what others share, the photos and
/// notes of a live session, the digital journals, what was recorded for another phone, the sound
/// that others may hear, and the recordings and videos for the cloud.
typedef WhatWaits = ({bool offline, int waiting, int refused, bool isQuiet});

final whatWaitsProvider = Provider<WhatWaits>((ref) {
  final kept = ref.watch(
    keptProvider.select(
      (now) => (offline: now.offline, waiting: now.waiting, refused: now.refused.length),
    ),
  );
  final live = ref.watch(
    liveOutboxProvider.select(
      (now) => (
        offline: now.offline && now.waiting.isNotEmpty,
        waiting: now.waiting.length,
        refused: now.refused.length,
      ),
    ),
  );
  final journals = ref.watch(journalStockProvider.select((stock) => stock?.left ?? 0));
  final (passing, shares, cloud, videos) = (
    ref.watch(passingUnsentProvider),
    ref.watch(sharesUnsentProvider),
    ref.watch(cloudUnsentProvider),
    ref.watch(videoCloudUnsentProvider),
  );
  final offline = kept.offline || live.offline, refused = kept.refused + live.refused;
  return (
    offline: offline,
    waiting: kept.waiting + live.waiting + journals + passing + shares + cloud + videos,
    refused: refused,
    // With a connection a photo of a live session or a line in a journal is there in a moment.
    isQuiet: !offline && refused == 0 && kept.waiting == 0,
  );
});
