import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import '../../i18n/tr.dart';

/// The phone's microphone, for as long as someone is at it.
abstract interface class Microphone {
  /// There is one, and this app can keep what it hears.
  bool get isThere;

  /// Asks for it if that wasn't done yet.
  Future<bool> isAllowed();

  /// What's heard from now on, in AAC with ADTS heads. It ends when [close] is called, or when
  /// the phone takes the microphone away for good.
  Future<Stream<Uint8List>> open();

  /// How loud it is now, 0 to 1.
  Future<double> level();
  Future<void> close();

  /// While this is on, the phone lets it listen with its screen off, or with another app on it,
  /// and says so in a quiet notification.
  Future<void> stayAwake({required bool on, String title, String text});

  /// In percent; null when that's not known.
  Future<int?> battery();
}

final microphoneProvider = Provider<Microphone>((ref) => PhoneMicrophone());

class PhoneMicrophone implements Microphone {
  static const _line = MethodChannel('snailog/recording');

  AudioRecorder? _recorder;

  /// To listen what's good enough: `--dart-define=SOUND_KBPS=48`. Speech and pens on paper
  /// need little; an evening at 32 is as large as six photos.
  static const _kbps = int.fromEnvironment('SOUND_KBPS', defaultValue: 32);

  @override
  bool get isThere =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<bool> isAllowed() async =>
      isThere && await (_recorder ??= AudioRecorder()).hasPermission();

  @override
  Future<Stream<Uint8List>> open() => (_recorder ??= AudioRecorder()).startStream(
    RecordConfig(
      bitRate: _kbps * 1000,
      sampleRate: 32000,
      numChannels: 1,
      // Nothing that takes noise away: here the noise is what it's about.
      androidConfig: const AndroidRecordConfig(
        audioSource: AndroidAudioSource.voiceRecognition,
        manageBluetooth: false,
      ),
      // Whoever has music on keeps it.
      iosConfig: const IosRecordConfig(
        categoryOptions: [
          IosAudioCategoryOption.mixWithOthers,
          IosAudioCategoryOption.defaultToSpeaker,
          IosAudioCategoryOption.allowBluetoothA2DP,
        ],
        allowHapticsAndSystemSoundsDuringRecording: true,
      ),
      // On Android another app that plays something is no reason to stop. An iPhone takes the
      // microphone away in a call, and gives it back.
      audioInterruption: defaultTargetPlatform == TargetPlatform.iOS
          ? AudioInterruptionMode.pauseResume
          : AudioInterruptionMode.none,
    ),
  );

  @override
  Future<double> level() async {
    final recorder = _recorder;
    return recorder == null ? 0 : loudness((await recorder.getAmplitude()).current);
  }

  /// From what's measured (0 is as loud as can be, -160 nothing) to how high it's drawn. A pen
  /// on paper is around -50.
  static double loudness(double decibel) =>
      decibel.isFinite ? math.pow(((decibel + 62) / 62).clamp(0.0, 1.0), 1.4).toDouble() : 0;

  @override
  Future<void> close() async {
    await _recorder?.stop();
  }

  @override
  Future<void> stayAwake({required bool on, String title = '', String text = ''}) async {
    if (!isThere) return;
    try {
      await _line.invokeMethod<void>(on ? 'on' : 'off', {
        'title': title,
        'text': text,
        'channel': tr('Recording'),
      });
    } on Object catch (error) {
      // It's heard all the same, as long as the app is on the screen.
      debugPrint('Recording: $error');
    }
  }

  @override
  Future<int?> battery() async {
    if (!isThere) return null;
    try {
      final percent = await _line.invokeMethod<int>('battery');
      return percent != null && percent >= 0 && percent <= 100 ? percent : null;
    } on Object {
      return null;
    }
  }
}
