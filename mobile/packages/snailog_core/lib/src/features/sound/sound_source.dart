import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cloud/cloud.dart';
import 'course.dart';
import 'replay.dart';
import 'sound_piece.dart';
import 'sound_voice.dart';
import 'sounds.dart';

/// Where a piece can be heard from: this phone, or where it says.
final soundAddressProvider = Provider<Future<Uri?> Function(SoundPiece piece)>(
  (ref) => (piece) async {
    final whole = piece.whole ?? piece;
    if (whole.source case final source?) return source;
    final store = await ref.read(soundStoreProvider.future);
    if ((await store.file(whole.id))?.uri case final here?) return here;
    return whole.here ? null : ref.read(cloudProvider.notifier).addressOf(whole);
  },
);

/// Goes through [course], with a voice of its own.
Replay replayOf(WidgetRef ref, TickerProvider on, Course course) => Replay(
  course,
  voice: ref.read(soundVoiceProvider)(),
  address: ref.read(soundAddressProvider),
  on: on,
);
