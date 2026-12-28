import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../core/storage/preferences.dart';

/// The papers on the home page that can be moved up and down.
enum HomeCard { paper, digital, feed, stats, rest }

/// The order someone put them in, kept on this device.
class HomeOrder extends Notifier<List<HomeCard>> {
  static const _key = 'home_order';

  @override
  List<HomeCard> build() {
    final kept = {
      for (final name in ref.watch(preferencesProvider)?.getStringList(_key) ?? const <String>[])
        ?HomeCard.values.asNameMap()[name],
    }.toList();
    // One that's new since then comes after the one it follows by itself.
    for (final card in HomeCard.values) {
      if (kept.contains(card)) continue;
      final before = card.index == 0 ? -1 : kept.indexOf(HomeCard.values[card.index - 1]);
      kept.insert(before + 1, card);
    }
    return kept;
  }

  /// Moves one of the [shown] cards; those that aren't to be seen now keep their place.
  void move(List<HomeCard> shown, int from, int to) {
    final moved = [...shown];
    moved.insert(to, moved.removeAt(from));
    final next = moved.iterator;
    _keep([for (final card in state) shown.contains(card) ? (next..moveNext()).current : card]);
  }

  /// [card] goes right above [other], if it was below it.
  void putFirst(HomeCard card, HomeCard other) {
    if (state.indexOf(card) < state.indexOf(other)) return;
    final rest = [...state]..remove(card);
    _keep(rest..insert(rest.indexOf(other), card));
  }

  void _keep(List<HomeCard> order) {
    state = order;
    ref.read(preferencesProvider)?.setStringList(_key, [for (final card in state) card.name]);
  }
}

/// Whether this version has the digital journal.
final hasDigitalProvider = Provider<bool>((_) => AppConfig.journalCanvas);

final homeOrderProvider = NotifierProvider<HomeOrder, List<HomeCard>>(HomeOrder.new);
