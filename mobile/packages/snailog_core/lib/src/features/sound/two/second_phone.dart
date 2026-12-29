import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../../i18n/tr.dart';
import '../microphone.dart';
import '../sound_piece.dart';
import '../sound_recorder.dart';
import '../sounds.dart';
import 'passing.dart';
import 'room_line.dart';

enum SecondPhase {
  none,

  /// Another phone of theirs asks for this one.
  asked,
  joining,
  on,

  /// It's over, and what was heard goes to the main phone.
  over,
}

/// [title] is what they're at on the main phone, [ahead] how far its clock is behind the server.
typedef Asking = ({String id, String title, int ahead});

class SecondNow {
  const SecondNow({
    this.phase = SecondPhase.none,
    this.room,
    this.linked = false,
    this.heard = false,
    this.problem,
  });

  final SecondPhase phase;
  final Asking? room;

  /// The main phone can be reached.
  final bool linked;

  /// There was something to be heard, once it's [SecondPhase.over].
  final bool heard;
  final String? problem;

  SecondNow but({SecondPhase? phase, bool? linked, bool? heard, String? Function()? problem}) =>
      SecondNow(
        phase: phase ?? this.phase,
        room: room,
        linked: linked ?? this.linked,
        heard: heard ?? this.heard,
        problem: problem == null ? this.problem : problem(),
      );
}

/// This phone as the microphone of another one: it lies beside the paper and records, whatever
/// happens to the connection. The other phone says when to pause and to stop; so can this one.
class SecondPhone extends Notifier<SecondNow> {
  RoomLine? _line;
  Timer? _tells;
  int? _battery;
  int _batteryAt = 0;
  bool _stopping = false;

  /// They'd rather not, or it's over.
  final _done = <String>{};
  DateTime? _looked;

  SoundRecorder get _recorder => ref.read(soundRecorderProvider.notifier);
  SoundNow get _sound => ref.read(soundRecorderProvider);

  @override
  SecondNow build() {
    ref.onDispose(_hangUp);
    return const SecondNow();
  }

  void _hangUp() {
    _tells?.cancel();
    _line?.close();
    _line = null;
  }

  /// Whether another phone asks for this one: when the app is opened, looked at again, or told
  /// by a push ([asked]).
  Future<void> look({bool asked = false}) async {
    if (state.phase != SecondPhase.none || _sound.on) return;
    if (!ref.read(microphoneProvider).isThere) return;
    final now = DateTime.now();
    if (!asked && _looked != null && now.difference(_looked!) < const Duration(seconds: 5)) return;
    _looked = now;
    try {
      final room = (await ref.read(snailogApiProvider).sound.soundRoomRetrieve()).rooms.firstOrNull;
      if (room == null || room.device == ref.read(phoneIdProvider) || _done.contains(room.id)) {
        return;
      }
      if (state.phase != SecondPhase.none || _sound.on) return;
      state = SecondNow(
        phase: SecondPhase.asked,
        room: (id: room.id, title: room.title, ahead: room.ahead),
      );
    } on Object catch (error) {
      debugPrint('Second phone: $error');
    }
  }

  /// Just the app, please; or it's all done.
  void leave() {
    if (state.room case final room?) _done.add(room.id);
    _hangUp();
    state = const SecondNow();
  }

  Future<void> join() async {
    final room = state.room;
    if (room == null || state.phase != SecondPhase.asked) return;
    state = state.but(phase: SecondPhase.joining, problem: () => null);
    final linking = Completer<void>();
    _stopping = false;
    final line = _line = RoomLine(
      ref,
      room: room.id,
      onHeard: _hear,
      onLinked: () {
        if (!linking.isCompleted) linking.complete();
        state = state.but(linked: true);
        unawaited(_tell());
      },
      onLost: () => state = state.but(linked: false),
    );
    // Its clock has to be known once: without that nothing would be beside the right moment.
    final there = await linking.future
        .then((_) => true)
        .timeout(const Duration(seconds: 12), onTimeout: () => false);
    if (state.phase != SecondPhase.joining) return;
    if (!there) return _cant(tr('Couldn’t reach the main phone. Try again.'));
    _recorder.behind = line.ahead - room.ahead;
    final begun = await _recorder.start((kind: SoundKind.passing, id: room.id), title: room.title);
    if (!begun) return _cant(_sound.problem ?? '');
    state = state.but(phase: SecondPhase.on);
    _tells = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_tell()));
    unawaited(_tell());
  }

  void _cant(String why) {
    _hangUp();
    state = state.but(phase: SecondPhase.asked, linked: false, problem: () => why);
  }

  /// How it's going here.
  Future<void> _tell() async {
    final line = _line, room = state.room;
    if (line == null || room == null || !line.isLinked) return;
    if (state.phase == SecondPhase.over) {
      return line.say({'room': room.id, 'over': true, 'total': (await _pieces()).length});
    }
    if (state.phase != SecondPhase.on || _stopping) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _batteryAt > 30000) {
      _batteryAt = now;
      _battery = await ref.read(microphoneProvider).battery();
    }
    final wave = _recorder.wave.value;
    final on = _sound.phase != SoundPhase.paused;
    line.say({
      'room': room.id,
      'on': on,
      'ms': _recorder.heard.value,
      'battery': ?_battery,
      if (on)
        'levels': [
          for (final one in wave.skip(wave.length > 10 ? wave.length - 10 : 0)) (one * 100).round(),
        ],
    });
  }

  Future<List<SoundPiece>> _pieces() async => [
    for (final piece in await ref.read(soundsProvider.future))
      if (piece.about == (kind: SoundKind.passing, id: state.room?.id)) piece,
  ];

  void _hear(Said message) {
    final room = state.room?.id;
    switch (message) {
      case {'type': 'want', 'room': final String about, 'want': final String want}
          when about == room:
        switch (want) {
          case 'go':
            if (_sound.phase == SoundPhase.paused) unawaited(resume());
          case 'pause':
            if (_sound.listens) unawaited(pause());
          case 'stop':
            unawaited(stop());
        }
      case {'type': 'taken', 'id': final String id}:
        unawaited(ref.read(passingProvider.notifier).taken(id));
      case {'type': 'said', 'say': {'room': final String about, 'full': final String phone}}
          when about == room && phone == ref.read(phoneIdProvider):
        unawaited(_notNeeded());
    }
  }

  Future<void> _notNeeded() async {
    if (_stopping || state.phase != SecondPhase.on) return;
    _stopping = true;
    _tells?.cancel();
    final sounds = ref.read(soundsProvider.notifier);
    for (final sound in await _recorder.stop()) {
      await sounds.remove(sound);
    }
    _hangUp();
    state = state.but(
      phase: SecondPhase.over,
      problem: () => tr('Another phone is listening already.'),
    );
  }

  Future<void> pause() async {
    await _recorder.pause();
    await _tell();
  }

  Future<void> resume() async {
    await _recorder.resume();
    await _tell();
  }

  Future<void> stop() async {
    if (_stopping || state.phase != SecondPhase.on) return;
    _stopping = true;
    _tells?.cancel();
    await _recorder.stop();
    _recorder.behind = 0;
    final heard = (await _pieces()).isNotEmpty;
    state = state.but(phase: SecondPhase.over, heard: heard);
    await _tell();
    unawaited(ref.read(passingProvider.notifier).go());
  }
}

final secondPhoneProvider = NotifierProvider<SecondPhone, SecondNow>(SecondPhone.new);
