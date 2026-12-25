import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/storage/preferences.dart';

/// Light, dark, or as the phone is; kept on this device.
class ThemeModeController extends Notifier<ThemeMode> {
  static const _key = 'theme_mode';

  @override
  ThemeMode build() =>
      ThemeMode.values.asNameMap()[ref.watch(preferencesProvider)?.getString(_key)] ??
      ThemeMode.system;

  void choose(ThemeMode mode) {
    state = mode;
    ref.read(preferencesProvider)?.setString(_key, mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);
