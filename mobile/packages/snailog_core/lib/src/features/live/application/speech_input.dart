import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/widgets.dart' show WidgetsBinding, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../../i18n/tr.dart';

/// Turning speech into text, with the device's (or browser's) own recognizer. One
/// listen at a time.
abstract interface class SpeechInput {
  /// Asks for the microphone if needed and listens until [stop], or a long silence.
  /// [onWords] gets everything heard so far, corrected as it goes, and once more shortly
  /// after the end; [onEnd] is called once, when the microphone is off, with what went
  /// wrong if anything did.
  Future<void> listen({
    required String locale,
    required void Function(String words) onWords,
    required void Function(String? problem) onEnd,
  });

  /// Stop listening; the last words may still come.
  Future<void> stop();

  /// Stop, and hear nothing more of it.
  Future<void> cancel();
}

/// A seam for tests, which have no microphone.
final speechInputProvider = Provider<SpeechInput>((ref) => DeviceSpeech());

class DeviceSpeech implements SpeechInput {
  final _speech = SpeechToText();

  /// Counts listens, so whatever arrives late from an earlier one is dropped.
  int _turn = 0;

  @override
  Future<void> listen({
    required String locale,
    required void Function(String words) onWords,
    required void Function(String? problem) onEnd,
  }) async {
    final turn = ++_turn;
    var begun = false;
    var ended = false;
    void end(String? problem) {
      if (ended || turn != _turn) return;
      ended = true;
      onEnd(problem);
    }

    // The recognizer is shared and set up only once: point it at this listen each time.
    _speech
      ..errorListener = ((error) {
        debugPrint('Speech: ${error.errorMsg}');
        end(speechProblem(error.errorMsg));
      })
      ..statusListener = (status) {
        // Until this listen has begun, an end is the previous one's.
        if (status == SpeechToText.listeningStatus) {
          begun = true;
        } else if (begun) {
          end(null);
        }
      };
    try {
      final ready = await _speech.initialize(
        onError: _speech.errorListener,
        onStatus: _speech.statusListener,
        // Headset microphones would need another permission on Android.
        options: [SpeechToText.androidNoBluetooth],
      );
      if (turn != _turn) return;
      if (!ready) return end(speechProblem('not-allowed'));
      await _speech.listen(
        onResult: (result) {
          if (turn == _turn) onWords(result.recognizedWords);
        },
        listenOptions: SpeechListenOptions(
          localeId: locale,
          listenMode: ListenMode.dictation,
          autoPunctuation: true,
          pauseFor: const Duration(seconds: 8),
        ),
      );
    } on Object catch (error) {
      debugPrint('Speech: $error');
      end(tr('Voice input isn’t available here.'));
    }
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() {
    _turn++;
    return _speech.cancel();
  }
}

/// What to tell someone about a recognizer's error code (browsers and phones each have
/// their own).
String speechProblem(String code) {
  final name = code.toLowerCase();
  if (name.contains('not-allowed') || name.contains('permission')) {
    return tr('Allow the microphone for this app to speak a note.');
  }
  if (name.contains('no-speech') || name.contains('no_match') || name.contains('timeout')) {
    return tr('Didn’t catch that. Try again, a little closer to the microphone.');
  }
  if (name.contains('network')) return tr('Voice input needs a connection. Try again.');
  if (name.contains('language')) return tr('This device can’t listen in that language.');
  return tr('Voice input isn’t available here.');
}

/// Languages to speak in: the device's own first, then the app's, then the ones
/// snailog is used in most.
List<Locale> speechLocales() {
  final seen = <String>{};
  return [
    for (final locale in [
      WidgetsBinding.instance.platformDispatcher.locale,
      if (_region[appLanguage] case final region?) Locale(appLanguage.locale.languageCode, region),
      const Locale('id', 'ID'),
      const Locale('en', 'US'),
    ])
      if (locale.languageCode != 'und' && seen.add(locale.languageCode)) locale,
  ];
}

/// Recognizers want to know where a language is spoken.
const _region = {
  AppLanguage.malay: 'MY',
  AppLanguage.japanese: 'JP',
  AppLanguage.korean: 'KR',
  AppLanguage.chinese: 'TW',
  AppLanguage.thai: 'TH',
  AppLanguage.german: 'DE',
  AppLanguage.french: 'FR',
  AppLanguage.spanish: 'ES',
  AppLanguage.portuguese: 'BR',
  AppLanguage.italian: 'IT',
  AppLanguage.polish: 'PL',
};

String speechLanguage(Locale locale) => locale.languageCode == 'id'
    ? 'Bahasa Indonesia'
    : AppLanguage.forPhone(locale)?.ownName ?? locale.toLanguageTag();

/// The language spoken in, kept while the app runs.
class SpeechLocale extends Notifier<Locale> {
  @override
  Locale build() => speechLocales().first;

  void choose(Locale locale) => state = locale;
}

final speechLocaleProvider = NotifierProvider<SpeechLocale, Locale>(SpeechLocale.new);
