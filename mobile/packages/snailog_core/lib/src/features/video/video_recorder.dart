import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleListener;

import '../../core/network/photo_upload.dart' show thumbnailSide;
import '../../core/phone.dart';
import '../../core/uuid.dart';
import '../../i18n/tr.dart';
import '../live/application/live_outbox.dart';
import '../live/application/live_providers.dart';
import '../sound/microphone.dart';
import '../sound/sound_piece.dart';
import '../sound/sound_recorder.dart';
import 'footage.dart';
import 'stage_camera.dart';
import 'video_piece.dart';
import 'video_store.dart';
import 'videos.dart';

enum VideoPhase { idle, starting, recording, paused }

/// What the video recorder is at.
class VideoNow {
  const VideoNow({
    this.phase = VideoPhase.idle,
    this.about,
    this.title = '',
    this.done = const [],
    this.problem,
    this.warm = false,
    this.hot = false,
  });

  final VideoPhase phase;
  final SoundAbout? about;
  final String title;

  /// The pieces of this time that are complete.
  final List<VideoPiece> done;

  /// Why it stopped by itself, or couldn't begin.
  final String? problem;

  /// The phone is getting hot.
  final bool warm;

  /// It's too hot, and paused for that.
  final bool hot;

  /// Someone began it, and didn't stop it yet.
  bool get on => phase != VideoPhase.idle;
  bool get films => phase == VideoPhase.recording;

  VideoNow but({
    VideoPhase? phase,
    List<VideoPiece>? done,
    String? Function()? problem,
    bool? warm,
    bool? hot,
  }) => VideoNow(
    phase: phase ?? this.phase,
    about: about,
    title: title,
    done: done ?? this.done,
    problem: problem == null ? this.problem : problem(),
    warm: warm ?? this.warm,
    hot: hot ?? this.hot,
  );
}

/// Records a video of what someone makes, from when they say so until they stop, whatever panel
/// is on the stage in between. In that time no photos are taken by themselves, and the sound is
/// the video's own: the recording of the sound alone waits, and goes on after it.
class VideoRecorder extends Notifier<VideoNow> {
  static const pieceLasts = Duration(minutes: 5);

  /// Less room than this on the phone, and it stops: photos and the app itself need some too.
  static const leastRoom = 500 * 1000 * 1000;

  /// How hot a phone says it is. At 3 it only slows itself down, which is worth a word; at 4 it has
  /// done all it can, and after that it turns things off: what's being recorded can be lost.
  static const getsHot = 3, tooHot = 4;

  /// Not every phone says that by itself, so there's its battery too, in degrees: from here on it's
  /// said, here it pauses, and it doesn't begin (again) until it's cooler than that. A phone that
  /// films for an hour settles at about 48, and a battery can take up to 60 while it's used.
  static const (double, double, double) battery = (52, 55, 53);

  /// How long it's been recording this time, without the pauses, in milliseconds.
  final length = ValueNotifier(0);

  /// Whether videos have their own sound, from the next one on.
  bool heard = true;

  /// How the phone was when it was last looked at.
  final phone = ValueNotifier<PhoneState?>(null);

  /// How long a video [free] bytes have room for; a bit less than it takes, to be sure.
  static Duration fits(int free) =>
      Duration(minutes: math.max(0, free - leastRoom) ~/ (600 * 1000 * 1000 / 60));

  DateTime Function() get _clock => ref.read(soundClockProvider);
  StageCamera get _camera => ref.read(stageCameraProvider.notifier);
  SoundRecorder get _sound => ref.read(soundRecorderProvider.notifier);

  Lens? _lens;
  int? _began;
  bool _hears = false;
  Timer? _second;

  /// Which time this is, and since when.
  String _take = '';
  DateTime _start = DateTime(0);

  /// When what's recorded right now began, in milliseconds since 1970; null while nothing is.
  int? get since => _began;

  /// The one that's recorded now; null when none is.
  String? get take => state.on ? _take : null;
  int _ticks = 0;

  /// Whoever began, paused or stopped is served one after the other.
  Future<void> _doing = Future.value();

  Future<T> _then<T>(Future<T> Function() what) {
    final done = _doing.then((_) => what());
    _doing = done.then((_) {}, onError: (Object error) => debugPrint('Video: $error'));
    return done;
  }

  @override
  VideoNow build() {
    // Behind another app, or with the screen off, the phone takes the camera away.
    final seen = AppLifecycleListener(
      onHide: () => unawaited(
        _rest(tr('The video paused because you left the app. What was recorded is kept.')),
      ),
    );
    ref.onDispose(() {
      seen.dispose();
      _second?.cancel();
    });
    return const VideoNow();
  }

  /// What's being recorded; null when nothing is.
  SoundAbout? get of => state.on ? state.about : null;

  /// False when it can't: [VideoNow.problem] says why.
  Future<bool> start(SoundAbout about, {String title = ''}) => _then(() async {
    if (state.on) return true;
    length.value = 0;
    _take = newUuid();
    _start = _clock();
    state = VideoNow(phase: VideoPhase.starting, about: about, title: title);
    if (await _roll()) {
      _tell(going: true);
      return true;
    }
    state = VideoNow(problem: state.problem);
    await _giveBack();
    return false;
  });

  Future<bool> resume() => _then(() async {
    if (state.phase != VideoPhase.paused) return state.films;
    state = state.but(phase: VideoPhase.starting, problem: () => null);
    if (await _roll()) return true;
    state = state.but(phase: VideoPhase.paused);
    return false;
  });

  Future<void> pause() => _rest(null);

  /// It waits; [why] when nobody asked for it.
  Future<void> _rest(String? why, {bool hot = false}) => _then(() async {
    if (!state.films) return;
    state = state.but(phase: VideoPhase.paused, problem: () => why, hot: hot);
    await _cut();
    _camera.release();
    _tell(going: true);
    await _sound.waitsFor(tr('Recording is paused'));
  });

  /// Done. The pieces of this time.
  Future<List<VideoPiece>> stop() async {
    if (!ref.mounted) return const [];
    return _then(() async {
      if (!state.on) return const [];
      state = state.but(phase: VideoPhase.starting, problem: () => null);
      await _cut();
      _camera.release();
      final done = state.done;
      _tell(going: false);
      state = const VideoNow();
      await _giveBack();
      return done;
    });
  }

  /// With its own sound or without, also in the middle of it.
  Future<void> hear({required bool on}) async {
    heard = on;
    if (!state.films) return _camera.turnTo((film: true, heard: on));
    await _then(() async {
      if (!state.films) return;
      await _cut();
      if (!await _roll(goesOn: true)) state = state.but(phase: VideoPhase.paused);
    });
  }

  /// It's a moment of the live session, like a photo or a note: kept here and sent from here in
  /// the same way (`live_outbox.dart`), with how it looks by now. Again after each piece.
  void _tell({required bool going}) {
    final about = state.about;
    if (about == null || about.kind != SoundKind.live) return;
    final (take, done, start) = (_take, state.done, _start);
    final heard = _hears || done.any((piece) => piece.heard);
    told = told
        .then((_) => _tellNow(about.id, take, done, start: start, heard: heard, going: going))
        .catchError((Object error) => debugPrint('Video: $error'));
  }

  /// Ends once all of it is with what waits to be sent.
  Future<void> told = Future.value();

  Future<void> _tellNow(
    String session,
    String take,
    List<VideoPiece> done, {
    required DateTime start,
    required bool heard,
    required bool going,
  }) async {
    final last = done.lastOrNull;
    final since = done.firstOrNull?.at ?? start;
    await _note(
      going ? {'take': take, 'about': session, 'began': since.millisecondsSinceEpoch} : null,
    );
    if (!going && last == null) {
      // Nothing of it could be kept: then it wasn't one.
      return ref.read(liveActionsProvider).removeUpdate(session, take);
    }
    Uint8List? still;
    if (last != null) {
      try {
        final store = await ref.read(videoStoreProvider.future);
        final file = File('${(await store.still(last.id)).path}.now');
        await ref
            .read(footageProvider)
            .still(
              await store.file(last.id),
              file,
              at: math.max(0, last.ms - 1500),
              // While it goes on it's sent as it is (`asItIs`). The last one, which may
              // be the cover, is as large as the video.
              side: going ? thumbnailSide : 1600,
              light: going,
            );
        still = await file.readAsBytes();
        await file.delete();
      } on Object catch (error) {
        debugPrint('Video: $error');
      }
    }
    await ref
        .read(liveOutboxProvider.notifier)
        .film(
          session,
          id: take,
          at: since,
          video: (
            ms: done.fold(0, (sum, piece) => sum + piece.ms),
            heard: heard,
            going: going,
            parts: done.isEmpty ? const [] : VideoTake(done).parts,
          ),
          still: still,
        );
  }

  /// What's being recorded, for when the app is gone in the middle of it.
  Future<void> _note(Map<String, Object?>? what) async =>
      (await ref.read(videoStoreProvider.future)).note(what == null ? null : jsonEncode(what));

  /// The app was gone while it was recording: it's over, as long as what was kept of it.
  Future<void> tidy() => _then(() async {
    if (state.on) return;
    final store = await ref.read(videoStoreProvider.future);
    final left = await store.noted();
    if (left == null) return;
    final json = jsonDecode(left) as Map<String, Object?>;
    final (take, session) = (json['take']! as String, json['about']! as String);
    final pieces = [
      for (final piece in await store.load())
        if (piece.take == take) piece,
    ];
    if (pieces.isEmpty) {
      await ref.read(liveActionsProvider).removeUpdate(session, take);
    } else {
      final video = VideoTake(pieces);
      await ref
          .read(liveOutboxProvider.notifier)
          .film(
            session,
            id: take,
            at: DateTime.fromMillisecondsSinceEpoch(json['began']! as int),
            video: (ms: video.ms, heard: video.heard, going: false, parts: video.parts),
            there: true,
          );
    }
    await store.note(null);
  });

  /// A new piece begins.
  Future<bool> _roll({bool goesOn = false}) async {
    try {
      final phone = this.phone.value = await ref.read(phoneProvider).state();
      final from = goesOn ? battery.$2 : battery.$3;
      if (_stops(phone, from: from) case final why?) return _cant(why, hot: _hot(phone, from));
      // Another phone of theirs that listens goes on: the video needs no sound then.
      final far = ref.read(soundRecorderProvider).far != null;
      await _sound.makeWay(this);
      _hears = heard && !far && await ref.read(microphoneProvider).isAllowed();
      final lens = await _camera.hold(heard: _hears);
      if (lens == null) return _cant(tr('The camera isn’t available here.'));
      await lens.film();
      _lens = lens;
      _began = _clock().millisecondsSinceEpoch;
      _second ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      state = state.but(
        phase: VideoPhase.recording,
        problem: () => null,
        warm: _warms(phone),
        hot: false,
      );
      await _sound.waitsFor(tr('Recording a video'));
      return true;
    } on Object catch (error) {
      debugPrint('Video: $error');
      return _cant(tr('The video can’t be recorded now. Another app may be using the camera.'));
    }
  }

  bool _cant(String why, {bool hot = false}) {
    _camera.release();
    state = state.but(problem: () => why, hot: hot);
    return false;
  }

  Future<void> _giveBack() => _sound.comeBack(this);

  int get _doneMs => state.done.fold(0, (sum, piece) => sum + piece.ms);

  void _tick() {
    final began = _began;
    if (began == null || !state.films) return;
    final lasts = _clock().millisecondsSinceEpoch - began;
    length.value = _doneMs + lasts;
    if (++_ticks % 10 == 0) unawaited(look());
    if (lasts >= pieceLasts.inMilliseconds) unawaited(_turn(began));
  }

  /// It goes on in a new piece.
  Future<void> _turn(int began) => _then(() async {
    if (_began != began || !state.films) return;
    await _cut();
    if (!await _roll(goesOn: true)) state = state.but(phase: VideoPhase.paused);
    _tell(going: true);
  });

  @visibleForTesting
  Future<void> look() async {
    final phone = await ref.read(phoneProvider).state();
    if (!ref.mounted) return;
    this.phone.value = phone;
    if (_stops(phone, from: battery.$2) case final why?) {
      return _rest(why, hot: _hot(phone, battery.$2));
    }
    final warm = _warms(phone);
    if (state.films && warm != state.warm) state = state.but(warm: warm);
  }

  /// How warm it is by now, while it's paused.
  Future<void> feel() async {
    final now = await ref.read(phoneProvider).state();
    if (ref.mounted) phone.value = now;
  }

  static bool _hot(PhoneState phone, double from) =>
      (phone.heat ?? 0) >= tooHot || (phone.celsius ?? 0) >= from;

  /// Once it's said it stays a little longer, so it doesn't come and go.
  bool _warms(PhoneState phone) =>
      (phone.heat ?? 0) >= getsHot ||
      (phone.celsius ?? 0) >= (state.warm ? battery.$1 - 1 : battery.$1);

  static String? _stops(PhoneState phone, {required double from}) => switch (phone) {
    PhoneState(:final free?) when free < leastRoom => tr(
      'This phone has no room left for video. What was recorded is kept.',
    ),
    PhoneState(:final celsius?) when celsius >= from => tr(
      'Too hot for video now: {degrees} °C. It can go on below {less} °C.',
      {'degrees': celsius.toStringAsFixed(1), 'less': battery.$3.round()},
    ),
    PhoneState(:final heat?) when heat >= tooHot => tr(
      'This phone is too hot for video. Let it cool down; what was recorded is kept.',
    ),
    _ => null,
  };

  /// The piece ends, and it's kept.
  Future<void> _cut() async {
    final (lens, began) = (_lens, _began);
    _second?.cancel();
    _second = _lens = _began = null;
    if (lens == null || began == null) return;
    final ms = _clock().millisecondsSinceEpoch - began;
    try {
      final path = await lens.cut();
      final store = await ref.read(videoStoreProvider.future);
      final piece = VideoPiece(
        id: newUuid(),
        about: state.about!,
        take: _take,
        title: state.title,
        began: began,
        ms: ms,
        heard: _hears,
      );
      final kept = await store.take(piece, File(path));
      ref.read(videosProvider.notifier).put(kept);
      state = state.but(done: [...state.done, kept]);
    } on Object catch (error) {
      debugPrint('Video: $error');
      state = state.but(
        problem: () => tr('The last part of the video couldn’t be kept. What was before it is.'),
      );
    }
    length.value = _doneMs;
  }
}

final videoRecorderProvider = NotifierProvider<VideoRecorder, VideoNow>(VideoRecorder.new);
