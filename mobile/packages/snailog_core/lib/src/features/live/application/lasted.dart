import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../sound/sound_piece.dart';
import '../../sound/sound_recorder.dart';
import '../../sound/sounds.dart';
import '../../video/video_recorder.dart';
import 'span.dart';

/// What of a session went on for a while, for the timeline: a photo is a moment, a recording isn't.
class Lasted {
  const Lasted({this.videos = const {}, this.sounds = const []});

  /// By the moment they are; the pauses are what's between.
  final Map<String, List<Span>> videos;
  final List<Span> sounds;

  bool get isEmpty => videos.isEmpty && sounds.isEmpty;

  /// Sound and video at the same time: that takes two phones.
  bool get together => [
    for (final video in videos.values.expand((spans) => spans))
      for (final sound in sounds)
        if (_end(video) - sound.began > _touching && _end(sound) - video.began > _touching) video,
  ].isNotEmpty;

  static int _end(Span span) => span.ended ?? DateTime.now().millisecondsSinceEpoch;
  static const _touching = 3000;

  /// Something is still being recorded.
  bool get grows => [
    ...videos.values,
    sounds,
  ].any((spans) => spans.lastOrNull?.ended == null && spans.isNotEmpty);
}

extension LastedNow on WidgetRef {
  /// What went on in [session], and what still does on this phone. [sounds] when they aren't
  /// their own: those of the maker that others can hear.
  Lasted lasted(LiveSessionDetail session, {Iterable<SoundPiece>? sounds}) {
    final about = aboutLive(session.id);
    final filming = watch(videoRecorderProvider.select((now) => now.about == about ? now : null));
    // What it's at, to look again when that changes.
    watch(
      soundRecorderProvider.select((now) => (now.phase, now.about, now.far != null, now.waits)),
    );
    final film = read(videoRecorderProvider.notifier);
    final heard = sounds ?? watch(soundOfProvider(about))?.pieces ?? const <SoundPiece>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    return Lasted(
      videos: {
        for (final entry in session.timeline)
          if (filming != null && entry.id == film.take)
            entry.id: spansOf([
              for (final piece in filming.done) (began: piece.began, ended: piece.ended),
              if (filming.films) (began: film.since ?? now, ended: null),
            ])
          else if (entry.videoParts case final parts when parts.length > 1)
            entry.id: [
              for (var i = 0; i + 1 < parts.length; i += 2)
                (
                  began: entry.at.millisecondsSinceEpoch + parts[i],
                  ended: entry.at.millisecondsSinceEpoch + parts[i] + parts[i + 1],
                ),
            ],
      }..removeWhere((_, spans) => spans.isEmpty),
      sounds: spansOf([
        for (final piece in heard) (began: piece.began, ended: piece.ended),
        ...read(soundRecorderProvider.notifier).goingOn(about),
      ]),
    );
  }
}
