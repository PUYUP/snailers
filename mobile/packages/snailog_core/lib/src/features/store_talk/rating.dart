import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/preferences.dart';
import 'app_store.dart';

/// When to let the shop ask for a rating: back on Home right after publishing something,
/// from the third creation on, and months apart.
///
/// Play's rules: no question of our own before it ("Do you like snailog?"), and no button
/// that opens it, as it may show nothing.
class RatingAsker {
  RatingAsker(this._ref);

  final Ref _ref;

  static const _key = 'rating_asked_at';
  static const from = 3;
  static const _apart = Duration(days: 120);

  /// [before] and [after]: their published creations, at the last look and now.
  Future<void> creations(int before, int after) async {
    final store = _ref.read(appStoreProvider);
    final preferences = _ref.read(preferencesProvider);
    if (store == null || preferences == null || after <= before || after < from) return;
    final now = DateTime.now();
    final asked = preferences.getInt(_key);
    if (asked != null && now.difference(DateTime.fromMillisecondsSinceEpoch(asked)) < _apart) {
      return;
    }
    await preferences.setInt(_key, now.millisecondsSinceEpoch);
    try {
      await store.askForRating();
    } on Object {
      // Not installed from the shop, or it can't be reached: another time.
    }
  }
}

final ratingAskerProvider = Provider<RatingAsker>(RatingAsker.new);
