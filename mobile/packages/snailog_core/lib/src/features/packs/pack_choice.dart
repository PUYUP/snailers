import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/preferences.dart';
import '../../ui/packs/moments.dart';
import '../../ui/packs/pack.dart';
import '../pro/pro_status.dart';

/// What day it is, for the packs that are free on theirs.
final packClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Whether a pack can be used now: a free one, one whose days it is, or any with PRO.
final packOpenProvider = Provider<bool Function(WashiPack)>((ref) {
  final everything = ref.watch(hasEverythingProvider);
  final clock = ref.watch(packClockProvider);
  return (pack) => everything || pack.free || isMoment(pack, clock());
});

/// The app's own pack; kept on this device. New creations start with it, those there are
/// keep theirs.
class PackController extends Notifier<WashiPack> {
  static const _key = 'pack';

  @override
  WashiPack build() {
    final pack = WashiPack.of(ref.watch(preferencesProvider)?.getString(_key) ?? '');
    return ref.watch(packOpenProvider)(pack) ? pack : WashiPack.everyday;
  }

  void choose(WashiPack pack) {
    state = pack;
    ref.read(preferencesProvider)?.setString(_key, pack.id);
  }
}

final packProvider = NotifierProvider<PackController, WashiPack>(PackController.new);
