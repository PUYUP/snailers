import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/preferences.dart';

/// Whether this device has had its welcome: the snail's story and the choice of a language.
/// Where nothing can be kept (tests) there's none.
class Welcomed extends Notifier<bool> {
  static const key = 'welcomed';

  @override
  bool build() {
    final preferences = ref.watch(preferencesProvider);
    return preferences == null || (preferences.getBool(key) ?? false);
  }

  void done() {
    if (state) return;
    ref.read(preferencesProvider)?.setBool(key, true);
    state = true;
  }
}

final welcomedProvider = NotifierProvider<Welcomed, bool>(Welcomed.new);
