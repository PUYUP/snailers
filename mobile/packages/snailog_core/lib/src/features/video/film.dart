import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../i18n/tr.dart';
import '../sound/course.dart';
import '../sound/replay.dart';
import '../sound/sound_piece.dart';
import '../sound/sound_source.dart';
import '../sound/sound_voice.dart';
import 'video_piece.dart';
import 'video_store.dart';

/// A stretch of video that's played among the sounds of a [Course], in the same way.
class FilmPiece extends SoundPiece {
  FilmPiece(VideoPiece piece)
    : take = piece.take.isEmpty ? piece.id : piece.take,
      heard = piece.heard,
      super(id: piece.id, about: piece.about, title: piece.title, began: piece.began, ms: piece.ms);

  /// The moment it's of.
  final String take;
  final bool heard;

  @override
  bool get isFilm => true;
  @override
  bool get isSilent => !heard;

  static FilmPiece? of(SoundPiece piece) => switch (piece.whole ?? piece) {
    final FilmPiece film => film,
    _ => null,
  };
}

/// [films] beside the [sounds] of the same time: while another phone listened, the sound leads and
/// the silent video follows it. What's left is what leads by itself.
List<SoundPiece> besides(Iterable<FilmPiece> films, Iterable<SoundPiece> sounds) {
  final out = <SoundPiece>[];
  for (final film in films) {
    if (film.heard) {
      out.add(film);
      continue;
    }
    var from = film.began;
    void until(int to) {
      if (to - from >= 500) out.add(film.part(from - film.began, to - from));
    }

    for (final sound in [...sounds]..sort((a, b) => a.began.compareTo(b.began))) {
      if (sound.ended <= from || sound.began >= film.ended) continue;
      until(sound.began);
      from = math.max(from, sound.ended);
    }
    until(film.ended);
  }
  return out;
}

/// The screen on which films are played while a [Replay] goes on. A film is heard from here too,
/// and then it's what the replay goes by; everything else is heard by the voice it was given.
class FilmScreen extends ChangeNotifier implements SoundVoice {
  FilmScreen(Iterable<FilmPiece> films, {required this._voice, required this._file})
    : films = [...films]..sort((a, b) => a.began.compareTo(b.began));

  final List<FilmPiece> films;
  final SoundVoice _voice;
  final Future<File> Function(String id) _file;

  final _open = <String, Future<VideoPlayerController>>{};
  final _broken = <String>{};
  bool _gone = false;

  /// What's to be seen now; null when that isn't a film.
  FilmPiece? get shown => _shown;
  FilmPiece? _shown;

  /// Its picture, once it's there.
  VideoPlayerController? get picture => _picture;
  VideoPlayerController? _picture;
  bool get failed => _broken.contains(_shown?.id);

  // ---- as the voice

  /// The film the replay goes by.
  FilmPiece? _leads;
  VideoPlayerController? _leader;
  int _from = 0;
  int _turn = 0;

  @override
  Future<void> play(
    SoundPiece piece,
    Uri address, {
    required int from,
    required double speed,
  }) async {
    final turn = ++_turn;
    final film = FilmPiece.of(piece);
    final before = _leader;
    _leads = film;
    _leader = null;
    _from = from;
    if (film == null) {
      await before?.pause();
      if (turn == _turn) await _voice.play(piece, address, from: from, speed: speed);
      return;
    }
    await _voice.pause();
    final player = await _ready(film);
    if (before != player) await before?.pause();
    if (turn != _turn) return;
    await player.setVolume(film.heard ? 1 : 0);
    await _atSpeed(player, speed);
    await player.seekTo(Duration(milliseconds: from));
    if (turn != _turn) return;
    _leader = player;
    await player.play();
  }

  @override
  int get at => _leads == null ? _voice.at : _leader?.value.position.inMilliseconds ?? _from;

  @override
  bool get isOver => _leads == null ? _voice.isOver : _leader?.value.isCompleted ?? false;

  @override
  Future<void> setSpeed(double speed) async =>
      _leads == null ? await _voice.setSpeed(speed) : await _leader?.setPlaybackSpeed(speed);

  @override
  Future<void> pause() async {
    _turn++;
    final leader = _leader;
    _leads = null;
    _leader = null;
    await leader?.pause();
    await _voice.pause();
  }

  // ---- as the picture

  /// What the replay is at by now: shows the film of that moment, and keeps it at the same place
  /// when it isn't the one that leads.
  void follow(Replay replay) {
    if (_gone) return;
    final at = replay.time.millisecondsSinceEpoch;
    final film = _filmAt(at);
    if (film?.id != _shown?.id) {
      _shown = film;
      _picture = null;
      unawaited(_onlyNear());
      if (film != null) unawaited(_show(film));
      notifyListeners();
    }
    if (_leads != null) return;
    if (film == null) return;
    _want = (
      film: film,
      ms: math.min(at - film.began, film.ms),
      plays: replay.playing && !replay.held && at < film.ended,
      speed: replay.speed,
    );
    unawaited(_work());
  }

  /// Between two pieces of one video the last picture stays.
  FilmPiece? _filmAt(int at) {
    bool isOf(FilmPiece film) => film.began <= at && at < film.ended;
    if (_shown case final shown? when isOf(shown)) return shown;
    final index = films.lastIndexWhere((film) => film.began <= at);
    if (index < 0) return null;
    final film = films[index];
    if (isOf(film)) return film;
    final next = films.elementAtOrNull(index + 1);
    return next != null && next.take == film.take && next.began - film.ended <= 3000 ? film : null;
  }

  Future<void> _show(FilmPiece film) async {
    try {
      final player = await _ready(film);
      if (_gone || _shown?.id != film.id) return;
      _picture = player;
    } on Object {
      if (_gone || _shown?.id != film.id) return;
    }
    notifyListeners();
  }

  ({FilmPiece film, int ms, bool plays, double speed})? _want;
  bool _working = false;

  /// One after the other, and only what's wanted last: a finger goes faster than a film.
  Future<void> _work() async {
    if (_working) return;
    _working = true;
    while (true) {
      final want = _want;
      _want = null;
      if (want == null || _gone) break;
      if (_broken.contains(want.film.id)) continue;
      try {
        final player = await _ready(want.film);
        if (_gone || _leads != null || _shown?.id != want.film.id) continue;
        final now = player.value;
        final off = (now.position.inMilliseconds - want.ms).abs();
        if (!want.plays) {
          if (now.isPlaying) await player.pause();
          if (off > 80) await player.seekTo(Duration(milliseconds: want.ms));
          continue;
        }
        if (now.volume != 0) await player.setVolume(0);
        if (now.playbackSpeed != want.speed) await _atSpeed(player, want.speed);
        if (off > 700 * math.max(1, want.speed)) {
          await player.seekTo(Duration(milliseconds: want.ms));
        }
        if (!player.value.isPlaying && _leads == null) await player.play();
      } on Object catch (error) {
        debugPrint('Film: $error');
      }
    }
    _working = false;
  }

  /// Not every phone goes as fast as eight times: then it jumps along.
  static Future<void> _atSpeed(VideoPlayerController player, double speed) async {
    try {
      await player.setPlaybackSpeed(speed);
    } on Object catch (error) {
      debugPrint('Film: $error');
    }
  }

  Future<VideoPlayerController> _ready(FilmPiece film) => _open[film.id] ??= () async {
    // The sound of another phone may be heard with it.
    final player = VideoPlayerController.file(
      await _file(film.id),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    try {
      await player.initialize();
      return player;
    } on Object catch (error) {
      debugPrint('Film: $error');
      _broken.add(film.id);
      await player.dispose();
      rethrow;
    }
  }();

  /// The one that's shown, and the next one ready before it's needed: each of them takes a decoder
  /// of the phone.
  Future<void> _onlyNear() async {
    final shown = _shown;
    if (shown == null) return;
    final index = films.indexOf(shown);
    final next = films.elementAtOrNull(index + 1);
    for (final id in [..._open.keys]) {
      if (id == shown.id || id == next?.id || id == _leads?.id) continue;
      _close(_open.remove(id)!);
    }
    if (next != null && next.take == shown.take) _ready(next).ignore();
  }

  static void _close(Future<VideoPlayerController> one) =>
      unawaited(one.then((player) => player.dispose(), onError: (_) {}));

  @override
  Future<void> dispose() async {
    _gone = true;
    _turn++;
    super.dispose();
    _open.values.forEach(_close);
    _open.clear();
    await _voice.dispose();
  }
}

/// Goes through [course], in which there are films: [FilmScreen.follow] it.
(Replay, FilmScreen) filmsOf(
  WidgetRef ref,
  TickerProvider on,
  Course course,
  Iterable<FilmPiece> films,
) {
  final address = ref.read(soundAddressProvider), store = ref.read(videoStoreProvider.future);
  final screen = FilmScreen(
    films,
    voice: ref.read(soundVoiceProvider)(),
    file: (id) async => (await store).file(id),
  );
  final replay = Replay(
    course,
    voice: screen,
    address: (piece) async => FilmPiece.of(piece) == null ? await address(piece) : Uri(),
    on: on,
  );
  void follow() => screen.follow(replay);
  replay.addListener(follow);
  replay.position.addListener(follow);
  return (replay, screen);
}

/// What's on the screen, over what else is on the stage: nothing when that isn't a film.
class FilmView extends StatelessWidget {
  const FilmView(this.screen, {super.key});

  final FilmScreen screen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: screen,
    builder: (context, _) {
      if (screen.shown == null) return const SizedBox.shrink();
      final player = screen.picture;
      return ColoredBox(
        color: const Color(0xFF2A231E),
        child: Center(
          child: screen.failed
              ? Text(
                  tr('This video can’t be played.'),
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                )
              : player == null
              ? const CircularProgressIndicator(color: Colors.white)
              : LayoutBuilder(
                  builder: (context, box) {
                    final (own, stage) = (player.value.aspectRatio, box.maxWidth / box.maxHeight);
                    // It fills the stage like the photos do, unless much of it would be lost.
                    final fills = math.max(own / stage, stage / own) < 1.2;
                    return SizedBox.expand(
                      child: FittedBox(
                        fit: fills ? BoxFit.cover : BoxFit.contain,
                        clipBehavior: Clip.hardEdge,
                        child: SizedBox(
                          width: own * 1000,
                          height: 1000,
                          child: VideoPlayer(player),
                        ),
                      ),
                    );
                  },
                ),
        ),
      );
    },
  );
}
