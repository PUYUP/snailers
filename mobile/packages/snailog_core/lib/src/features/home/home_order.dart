import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../core/storage/preferences.dart';

/// The papers on the home page that can be moved up and down.
enum HomeCard { paper, digital, planner, feed, stats, rest }

/// The order someone put them in, kept on this device.
class HomeOrder extends Notifier<List<HomeCard>> {
  static const _key = 'home_order', _planner = 'home_planner';

  /// Whether there has been a planner: then its card has a place, also before it's read.
  bool get hadPlanner => _hadPlanner || (ref.read(preferencesProvider)?.getBool(_planner) ?? false);
  bool _hadPlanner = false;

  /// There's a planner. Of the first one the card goes on top, once: from then on it's where
  /// someone puts it.
  void plannerIsHere() {
    if (hadPlanner) return;
    _hadPlanner = true;
    ref.read(preferencesProvider)?.setBool(_planner, true);
    _keep([HomeCard.planner, ...state.where((card) => card != HomeCard.planner)]);
  }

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
