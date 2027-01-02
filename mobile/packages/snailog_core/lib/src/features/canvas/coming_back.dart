/// What comes back, for the pages of the app that don't have the shelf with them: the journals on
/// paper, and the lists they're in.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import 'recall.dart';
import 'shelf.dart';

@immutable
class ComingBack {
  const ComingBack(this.shelf, this._all, this._days);

  factory ComingBack.of(Shelf shelf, DateTime now) {
    final days = <String, ({DateTime day, bool waits})>{};
    for (final one in Recalls.inTurn(shelf.recalls.values, now)) {
      final waits = one.waiting(now);
      if (waits ?? one.nextAfter(now) case final day? when !days.containsKey(one.page)) {
        days[one.page] = (day: day, waits: waits != null);
      }
    }
    return ComingBack(shelf, {...shelf.recalls.values}, days);
  }

  final Shelf shelf;
  final Set<Recall> _all;
  final Map<String, ({DateTime day, bool waits})> _days;

  /// When [page] comes, or came and waits since.
  ({DateTime day, bool waits})? on(String page) => _days[page];

  @override
  bool operator ==(Object other) =>
      other is ComingBack &&
      other.shelf == shelf &&
      setEquals(other._all, _all) &&
      mapEquals(other._days, _days);

  @override
  int get hashCode => Object.hash(shelf, Object.hashAllUnordered(_all));
}

/// Null while nobody's journals are open. Told by `JournalSync` at every change, also of one
/// that came from another phone.
class ComesBack extends Notifier<ComingBack?> {
  @override
  ComingBack? build() => null;

  void look(Shelf? shelf) => state = shelf == null ? null : ComingBack.of(shelf, DateTime.now());
}

final comingBackProvider = NotifierProvider<ComesBack, ComingBack?>(ComesBack.new);

/// A little ribbon at the edge of a page in a list: the day it comes back on.
class RecallSign extends StatelessWidget {
  const RecallSign({required this.day, this.waits = false, super.key});

  final DateTime day;

  /// It came, and nobody did anything about it yet.
  final bool waits;

  /// What it says to whoever can't see it.
  static String spoken(DateTime day, {required bool waits}) =>
      '${waits ? tr('Waiting for you') : tr('Take me back here')}, ${wholeDate(day)}';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: spoken(day, waits: waits),
      excludeSemantics: true,
      child: ClipPath(
        clipper: const Notched(5),
        child: ColoredBox(
          color: colors.primary,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 11, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 3,
              children: [
                Icon(
                  waits ? Icons.notifications_active_rounded : Icons.history_rounded,
                  size: 14,
                  color: colors.onPrimary,
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      shortDay(day),
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The end of a ribbon, cut out to a [depth].
class Notched extends CustomClipper<Path> {
  const Notched(this.depth);

  final double depth;

  @override
  Path getClip(Size size) => Path()
    ..addPolygon([
      Offset.zero,
      Offset(size.width, 0),
      Offset(size.width - depth, size.height / 2),
      Offset(size.width, size.height),
      Offset(0, size.height),
    ], true);

  @override
  bool shouldReclip(Notched old) => old.depth != depth;
}
