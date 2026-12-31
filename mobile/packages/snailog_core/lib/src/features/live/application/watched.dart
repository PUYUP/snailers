import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences.dart';

/// The live sessions that were opened on this phone, the last ones: they weren't missed.
class WatchedLives extends Notifier<List<String>> {
  static const _key = 'watched_lives', _most = 40;

  @override
  List<String> build() => ref.watch(preferencesProvider)?.getStringList(_key) ?? const [];

  void saw(String session) {
    if (state.contains(session)) return;
    state = [session, ...state.take(_most - 1)];
    ref.read(preferencesProvider)?.setStringList(_key, state);
  }
}

final watchedLivesProvider = NotifierProvider<WatchedLives, List<String>>(WatchedLives.new);
