import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/storage/preferences.dart';
import '../features/pro/pro_status.dart';
import 'palette.dart';

/// The app's colours; kept on this device. The others than honey come with snailog PRO: they
/// wait here while someone isn't a member.
class PaletteController extends Notifier<AppPalette> {
  static const _key = 'palette';
  static const _mixKey = 'palette_mix';

  @override
  AppPalette build() {
    if (!ref.watch(hasEverythingProvider)) return AppPalette.honey;
    final id = ref.watch(preferencesProvider)?.getString(_key);
    if (id == 'mix') return AppPalette.mixed(lastMix);
    return AppPalette.all.firstWhere((palette) => palette.id == id, orElse: () => AppPalette.honey);
  }

  /// What was mixed last, also while a ready-made one is in use.
  ColorMix get lastMix =>
      ColorMix.parse(ref.read(preferencesProvider)?.getString(_mixKey)) ?? const ColorMix();

  void choose(AppPalette palette) {
    state = palette;
    final preferences = ref.read(preferencesProvider);
    preferences?.setString(_key, palette.id);
    if (palette.mix case final mix?) preferences?.setString(_mixKey, '$mix');
  }
}

final paletteProvider = NotifierProvider<PaletteController, AppPalette>(PaletteController.new);
