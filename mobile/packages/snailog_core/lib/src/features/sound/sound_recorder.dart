import 'cloud/cloud.dart';

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/uuid.dart';
import '../../i18n/tr.dart';
import 'aac.dart';
import 'microphone.dart';
import '../live/application/span.dart';
import 'sound_piece.dart';
import 'sound_store.dart';
import 'sounds.dart';
import 'two/arrivals.dart';
import 'two/far_phone.dart';
import 'two/room_log.dart';

enum SoundPhase { idle, starting, recording, paused }

/// What the recorder is at.
class SoundNow {
  const SoundNow({
    this.phase = SoundPhase.idle,
    this.about,
    this.title = '',
    this.done = const [],
    this.problem,
    this.far,
    this.before = 0,
    this.waits = false,
  });

  final SoundPhase phase;

  /// What it's of now. In a journal that changes with the page.
  final SoundAbout? about;
  final String title;

  /// The pieces of this time that are complete.
  final List<SoundPiece> done;

  /// Why it stopped by itself, or couldn't begin.
  final String? problem;

  /// Another phone listens in place of this one, and how it's doing; null when it's this one.
  final FarNow? far;

  /// What there already was with [about] when it began, in milliseconds: it goes on from there.
  final int before;

  /// Someone else has the microphone for a while (a note that's spoken, a video): it goes on by
  /// itself after that.
  final bool waits;

  /// Someone began it, and didn't stop it yet.
  bool get on => phase != SoundPhase.idle;
  bool get listens => phase == SoundPhase.recording;

  SoundNow but({
    SoundPhase? phase,
    SoundAbout? about,
    String? title,
    List<SoundPiece>? done,
    String? Function()? problem,
    FarNow? Function()? far,
    int? before,
    bool? waits,
  }) => SoundNow(
    phase: phase ?? this.phase,
    about: about ?? this.about,
    title: title ?? this.title,
    done: done ?? this.done,
    problem: problem == null ? this.problem : problem(),
    far: far == null ? this.far : far(),
    before: before ?? this.before,
    waits: waits ?? this.waits,
  );
}

/// The piece that's being recorded.
class _Take {
  _Take(this.piece, this.writer);

  SoundPiece piece;
  final SoundWriter writer;
  final levels = BytesBuilder();
  int frames = 0;
  int ms = 0;
  int kept = 0;

  int get ends => piece.began + ms;

  SoundPiece get now => piece.but(ms: ms, levels: levels.toBytes());
}

/// Records what's to be heard while someone is at their journal, from when they say so until
/// they stop, on whichever screen they are in between. There's one microphone, so there's one
/// of this.
class SoundRecorder extends Notifier<SoundNow> {
  /// How long it's been recording this time, without the pauses, in milliseconds; what there was
  /// already is in [SoundNow.before]. It goes by what was heard and not by the clock: when nothing
  /// comes in, it stands still.
  final heard = ValueNotifier(0);

  /// How loud it was lately, the newest last, 0 to 1.
  final wave = ValueNotifier<List<double>>(const []);
  static const _waveLength = 56;

  static const _everyLevel = Duration(milliseconds: 200);

  /// To set in tests.
  static DateTime Function() clock = DateTime.now;

  /// How far this phone's clock is behind the one of the phone with the pictures, when that's
  /// another one.
  int behind = 0;

  /// Less came in than time went by: some of it was never heard. It's another piece from there,
  /// so what follows isn't heard too early. That's only so when it doesn't come after all.
  static const _gap = 1500;
  static const _patience = 1000;

  static const _keepEvery = 10000;

  /// What's being recorded; null when nothing is.
  SoundAbout? get of => state.on ? state.about : null;

  /// What's being recorded with [about] right now, here or by another phone, which has all of it
  /// until it's over.
  List<Span> goingOn(SoundAbout about) {
    if (_far case final far?) {
      return [
        for (final one in far.log.stretches)
          if (one.about == about) (began: one.from, ended: one.to),
      ];
    }
    return [
      for (final piece in state.done)
        if (piece.about == about) (began: piece.began, ended: piece.ended),
      if (state.about == about && state.listens && !state.waits)
        (began: _take?.piece.began ?? _now, ended: null),
    ];
  }

  Microphone get _mic => ref.read(microphoneProvider);

  SoundStore? _store;
  _Take? _take;
  AdtsCutter _cutter = AdtsCutter();
  Completer<void>? _ended;
  StreamSubscription<Uint8List>? _listening;
  Timer? _levels;
  int _loudest = 0;
  int _ticks = 0;

  /// What came in is worked off one after the other.
  Future<void> _work = Future.value();
  final _sealing = <Future<void>>[];

  /// The page was turned here: what follows belongs to the next one, without a gap.
  int? _from;

  /// What came in late, until it's clear whether that's a gap.
  final _late = <Uint8List>[];
  int? _lateSince;
  int _lateBegan = 0;

  /// Who has the microphone for a while: someone dictates, or records a video with its own sound.
  final _away = <Object>{};

  int get _now => ref.read(soundClockProvider)().millisecondsSinceEpoch + behind;

  /// In place of this phone's own microphone.
  FarPhone? _far;
  final _farWave = <double>[];
  int _farAt = 0;

  /// What other phones heard this time before, in milliseconds.
  int _farBefore = 0;

  /// After [stop]: some of it is still on its way from another phone.
  bool comes = false;

  @override
  SoundNow build() {
    ref.onDispose(() {
      _levels?.cancel();
      unawaited(_listening?.cancel());
      _far?.close();
    });
    return const SoundNow();
  }

  /// One higher each time it's stopped: who was still waiting for the microphone then, or for
  /// someone to allow it, has nothing to begin any more.
  int _turn = 0;

  /// False when it can't: [SoundNow.problem] says why.
  Future<bool> start(SoundAbout about, {String title = ''}) async {
    if (state.on) return true;
    final turn = _turn;
    state = SoundNow(phase: SoundPhase.starting, about: about, title: title);
    _begin();
    try {
      if (!await _mic.isAllowed()) {
        if (turn != _turn) return true;
        return _cant(tr('Allow the microphone for this app to record your sound.'));
      }
      if (turn != _turn) return true;
      _store = await ref.read(soundStoreProvider.future);
      state = state.but(before: await _already(about));
      await _mic.stayAwake(on: true, title: tr('Recording your sound'), text: title);
      await _open();
      if (turn != _turn) return await _tooLate();
    } on Object catch (error) {
      debugPrint('Recording: $error');
      await _mic.stayAwake(on: false);
      if (turn != _turn) return true;
      return _cant(tr('The microphone can’t be used now. Another app may be using it.'));
    }
    state = state.but(phase: SoundPhase.recording);
    return true;
  }

  /// How long it was heard before: someone who comes back to it goes on with it.
  Future<int> _already(SoundAbout about) async {
    final coming = ref.read(comingOfProvider(about)) ?? 0;
    try {
      return coming + ((await ref.read(soundsProvider.notifier).of(about))?.ms ?? 0);
    } on Object catch (error) {
      debugPrint('Recording: $error');
      return coming;
    }
  }

  /// It was stopped while the microphone was being opened.
  Future<bool> _tooLate() async {
    await _shut();
    await _mic.stayAwake(on: false);
    return true;
  }

  void _begin() {
    heard.value = _farBefore = 0;
    wave.value = const [];
    _from = null;
    comes = false;
  }

  bool _cant(String why) {
    state = SoundNow(problem: why);
    return false;
  }

  Future<void> _open() async {
    _cutter = AdtsCutter();
    final ended = _ended = Completer<void>();
    final sound = await _mic.open();
    _listening = sound.listen(
      (bytes) {
        final at = _now;
        _then(() => _hear(bytes, at));
      },
      onError: (Object error) => debugPrint('Recording: $error'),
      onDone: () {
        if (!ended.isCompleted) ended.complete();
        // Nobody asked for it: the phone took the microphone away.
        if (identical(_ended, ended) && state.listens && _away.isEmpty) {
          unawaited(_lost(tr('The microphone stopped. Tap Resume to go on.')));
        }
      },
      cancelOnError: false,
    );
    _levels = Timer.periodic(_everyLevel, (_) => unawaited(_measure()));
  }

  void _then(Future<void> Function() what) =>
      _work = _work.then((_) => what()).catchError((Object error) {
        debugPrint('Recording: $error');
        if (state.listens) {
          unawaited(_lost(tr('This phone has no room left for sound. What was recorded is kept.')));
        }
      });

  Future<void> _measure() async {
    final level = await _mic.level();
    if (!state.listens) return;
    final now = wave.value;
    wave.value = [...now.skip(math.max(0, now.length + 1 - _waveLength)), level];
    _loudest = math.max(_loudest, (level * 255).round());
    // Five times a second it's looked at, and twice a second it's written down.
    final due = ++_ticks * _everyLevel.inMilliseconds * SoundPiece.levelsASecond ~/ 1000;
    final take = _take;
    if (take == null) {
      _ticks = 0;
      return;
    }
    while (take.levels.length < math.min(due, take.ms * SoundPiece.levelsASecond ~/ 1000 + 1)) {
      take.levels.addByte(_loudest);
      _loudest = 0;
    }
  }

  Future<void> _hear(Uint8List bytes, int at) async {
    final frames = _cutter.add(bytes);
    if (frames.isEmpty) return;
    final lasts = _cutter.kind!.lasting(frames.length);
    final take = _take;
    if (take != null) {
      final waiting = _cutter.kind!.lasting(_late.length);
      if (at - take.ends - waiting - lasts > _gap) {
        if (_lateSince == null) {
          _lateSince = at;
          _lateBegan = at - lasts;
        }
        _late.addAll(frames);
        if (at - _lateSince! < _patience) return;
        await _close();
        _from = _lateBegan;
      } else {
        _late.addAll(frames);
      }
      final all = [..._late];
      _forgetLate();
      return _write(all, at);
    }
    return _write(frames, at);
  }

  void _forgetLate() {
    _late.clear();
    _lateSince = null;
  }

  Future<void> _write(List<Uint8List> frames, int at) async {
    final kind = _cutter.kind!;
    var take = _take;
    if (take == null) {
      final began = at - kind.lasting(frames.length);
      final from = _from;
      _from = null;
      final piece = SoundPiece(
        id: newUuid(),
        about: state.about!,
        title: state.title,
        began: from != null && (began - from).abs() < _gap + _patience ? from : began,
        open: true,
      );
      _ticks = 0;
      _loudest = 0;
      Sounds.going(piece.id);
      take = _take = _Take(piece, await _store!.begin(piece));
    }
    await take.writer.add(
      frames.length == 1 ? frames.single : (BytesBuilder(copy: false)..also(frames)).takeBytes(),
    );
    take.frames += frames.length;
    take.ms = kind.lasting(take.frames);
    heard.value = _doneMs + take.ms;
    if (take.ms - take.kept > _keepEvery) {
      take.kept = take.ms;
      await _store!.keep(take.now);
    }
  }

  int get _doneMs => _farBefore + state.done.fold(0, (sum, piece) => sum + piece.ms);

  /// The piece ends here.
  Future<void> _close() async {
    final take = _take;
    if (take == null) return;
    _take = null;
    final store = _store!;
    final piece = take.now;
    state = state.but(done: [...state.done, piece.but(open: false)]);
    try {
      await take.writer.close();
    } on Object catch (error) {
      debugPrint('Recording: $error'); // what's there already is kept
    }
    await store.keep(piece);
    // An hour of it takes a moment, and meanwhile it goes on.
    late final Future<void> sealing;
    sealing = () async {
      try {
        final whole = await store.seal(piece);
        ref.read(soundsProvider.notifier).put(piece.id, whole);
        state = state.but(
          done: [
            for (final one in state.done)
              if (one.id != piece.id) one else ?whole,
          ],
        );
      } on Object catch (error) {
        // It's still here as it was recorded: tried again when the app starts.
        debugPrint('Recording: $error');
      }
    }();
    _sealing.add(sealing);
    unawaited(sealing.whenComplete(() => _sealing.remove(sealing)));
  }

  /// The microphone is given back, and all that was heard is written.
  Future<void> _shut() async {
    _levels?.cancel();
    _levels = null;
    final ended = _ended;
    _ended = null;
    try {
      await _mic.close();
      await ended?.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    } on Object catch (error) {
      debugPrint('Recording: $error');
    }
    unawaited(_listening?.cancel());
    _listening = null;
    await _work;
    if (_late.isNotEmpty) {
      final late = [..._late];
      _forgetLate();
      try {
        await _close();
        _from = _lateBegan;
        await _write(late, _now);
      } on Object catch (error) {
        debugPrint('Recording: $error');
      }
    }
    try {
      await _close();
    } on Object catch (error) {
      debugPrint('Recording: $error');
    }
    _work = Future.value();
    _from = null;
  }

  Future<void> _lost(String why) async {
    if (!state.listens) return;
    state = state.but(phase: SoundPhase.paused, problem: () => why);
    await _shut();
  }

  Future<void> pause() async {
    if (_far case final far?) {
      if (!state.listens) return;
      state = state.but(phase: SoundPhase.paused);
      return far.pause();
    }
    if (!state.listens) return;
    state = state.but(phase: SoundPhase.paused, problem: () => null);
    await _shut();
    await _mic.stayAwake(on: true, title: tr('Recording is paused'), text: state.title);
  }

  Future<bool> resume() async {
    if (state.phase != SoundPhase.paused) return state.listens;
    if (_far case final far?) {
      _farAt = _now;
      state = state.but(phase: SoundPhase.recording);
      far.resume();
      return true;
    }
    final turn = _turn;
    state = state.but(phase: SoundPhase.starting, problem: () => null);
    try {
      await _open();
      await _mic.stayAwake(on: true, title: tr('Recording your sound'), text: state.title);
      if (turn != _turn) return await _tooLate();
    } on Object catch (error) {
      debugPrint('Recording: $error');
      state = state.but(
        phase: SoundPhase.paused,
        problem: () => tr('The microphone can’t be used now. Another app may be using it.'),
      );
      return false;
    }
    state = state.but(phase: SoundPhase.recording);
    return true;
  }

  /// Done. What there is now with each thing that was recorded this time, also from before; empty
  /// when nothing was heard.
  Future<List<SoundOf>> stop() => _stopping ??= _stop().whenComplete(() => _stopping = null);

  /// Two can ask for it at once: the button, and the page that's left.
  Future<List<SoundOf>>? _stopping;

  Future<List<SoundOf>> _stop() async {
    // The whole app can be gone together with the page that asks for it.
    if (!ref.mounted || !state.on) return const [];
    _turn++;
    state = state.but(phase: SoundPhase.starting, problem: () => null);
    if (_far == null) {
      await _shut();
      await _mic.stayAwake(on: false);
    } else {
      await _endFar();
    }
    await Future.wait([..._sealing]);
    final done = [for (final sound in SoundOf.all(state.done)) await _whole(sound)];
    state = const SoundNow();
    _store = null;
    _away.clear();
    behind = 0;
    unawaited(ref.read(cloudProvider.notifier).go());
    return done;
  }

  /// With what was recorded of it before.
  Future<SoundOf> _whole(SoundOf sound) async {
    try {
      return await ref.read(soundsProvider.notifier).of(sound.about) ?? sound;
    } on Object catch (error) {
      debugPrint('Recording: $error');
      return sound;
    }
  }

  /// A stretch of it was thrown away meanwhile: how long it is by now goes without.
  void forget(SoundPiece piece) {
    if (!state.on) return;
    if (state.done.any((one) => one.id == piece.id)) {
      state = state.but(
        done: [
          for (final one in state.done)
            if (one.id != piece.id) one,
        ],
      );
      heard.value = math.max(0, heard.value - piece.ms);
    } else if (piece.about == state.about) {
      state = state.but(before: math.max(0, state.before - piece.ms));
    }
  }

  /// Another phone of theirs listens from here on, closer to the paper; it has to say yes there
  /// first. Whether something is being recorded already or not.
  Future<void> useOther(SoundAbout about, {String title = ''}) async {
    if (_far != null) return;
    final goesOn = state.on;
    final turn = _turn;
    if (goesOn) {
      state = state.but(phase: SoundPhase.starting, problem: () => null);
      await _shut();
      await _mic.stayAwake(on: false);
    } else {
      _begin();
    }
    final asks = goesOn ? state : SoundNow(about: about, title: title);
    state = asks.but(phase: SoundPhase.starting, far: () => const FarNow(FarPhase.asking));
    final store = await ref.read(soundStoreProvider.future);
    final before = goesOn ? state.before : await _already(about);
    if (turn != _turn) return;
    _store = store;
    state = state.but(before: before);
    final log = RoomLog(id: newUuid())..begin(state.about!, state.title, _now);
    ref.read(arrivalsProvider.notifier).going = log.id;
    await store.keepRoom(log);
    _farWave.clear();
    _levels = Timer.periodic(_everyLevel, (_) => _farTicks());
    _far = FarPhone(
      ref,
      log,
      keep: store.keepRoom,
      onWave: (levels) => _farWave
        ..clear()
        ..addAll(levels),
      onChange: _farSays,
    );
  }

  void _farSays(FarNow far) {
    if (_far == null) return;
    if (far.phase == FarPhase.listening || far.phase == FarPhase.paused) _farAt = _now;
    state = state.but(
      far: () => far,
      phase: switch (far.phase) {
        FarPhase.asking => SoundPhase.starting,
        FarPhase.listening => SoundPhase.recording,
        FarPhase.paused => SoundPhase.paused,
        FarPhase.silent => state.phase == SoundPhase.starting ? SoundPhase.recording : state.phase,
        FarPhase.over => state.phase,
      },
    );
    if (far.phase == FarPhase.over) unawaited(stop());
  }

  /// It tells how it's doing every few seconds; in between it's as if it was here.
  void _farTicks() {
    final far = state.far;
    if (far == null) return;
    final since = state.listens ? _now - _farAt : 0;
    if (far.phase != FarPhase.asking) heard.value = _doneMs + far.ms + math.max(0, since);
    if (!state.listens || _farWave.isEmpty) return;
    final now = wave.value;
    wave.value = [...now.skip(math.max(0, now.length + 1 - _waveLength)), _farWave.removeAt(0)];
  }

  Future<void> _endFar() async {
    final far = _far;
    if (far == null) return;
    _far = null;
    _levels?.cancel();
    _levels = null;
    far.end();
    comes = comes || far.log.joined;
    _farBefore += far.now.ms;
    final arrivals = ref.read(arrivalsProvider.notifier)..going = null;
    await arrivals.add(far.log);
  }

  /// This phone listens itself again.
  Future<bool> useThis() async {
    if (_far == null) return state.on;
    await _endFar();
    state = state.but(phase: SoundPhase.paused, far: () => null);
    if (await _mic.isAllowed()) return resume();
    state = state.but(problem: () => tr('Allow the microphone for this app to record your sound.'));
    return false;
  }

  /// Another page is open now: what's heard from here on belongs to that one.
  void moveTo(SoundAbout about, {String title = ''}) {
    if (!state.on || state.about == about) return;
    if (_far case final far?) {
      state = state.but(about: about, title: title);
      return far.moveTo(about, title);
    }
    if (!state.listens) {
      state = state.but(about: about, title: title);
      return;
    }
    _then(() async {
      final from = _take?.ends;
      await _close();
      state = state.but(about: about, title: title);
      _from = from;
    });
  }

  /// [who] needs the microphone: someone speaks a note instead of typing it.
  Future<void> makeWay([Object who = 'speech']) async {
    if (!state.listens || _far != null) return;
    if (_away.isEmpty) {
      _away.add(who);
      state = state.but(waits: true);
      await _shut();
    } else {
      _away.add(who);
    }
  }

  /// What the phone says of it meanwhile, in place of that it's heard: [what] goes on.
  Future<void> waitsFor(String what) async {
    if (!state.listens || !state.waits) return;
    await _mic.stayAwake(on: true, title: what, text: state.title);
  }

  Future<void> comeBack([Object who = 'speech']) async {
    if (!_away.remove(who) || _away.isNotEmpty) return;
    if (state.waits) state = state.but(waits: false);
    if (!state.listens) return;
    try {
      await _mic.stayAwake(on: true, title: tr('Recording your sound'), text: state.title);
      await _open();
    } on Object catch (error) {
      debugPrint('Recording: $error');
      state = state.but(
        phase: SoundPhase.paused,
        problem: () => tr('The microphone can’t be used now. Another app may be using it.'),
      );
    }
  }
}

extension on BytesBuilder {
  void also(List<Uint8List> all) => all.forEach(add);
}

/// The clock of this phone.
final soundClockProvider = Provider<DateTime Function()>(
  (_) =>
      () => SoundRecorder.clock(),
);

final soundRecorderProvider = NotifierProvider<SoundRecorder, SoundNow>(SoundRecorder.new);

/// This phone records the sound itself, or paused that: there's no video then. With another phone
/// that listens there can be one.
final soundHereProvider = Provider<bool>(
  (ref) => ref.watch(soundRecorderProvider.select((now) => now.on && now.far == null)),
);
