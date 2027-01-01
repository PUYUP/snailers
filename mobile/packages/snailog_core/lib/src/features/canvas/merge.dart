import 'dart:math' as math;

import 'shelf.dart' show Json;

/// Bringing together what two devices did to the same thing, each going by [Json] it had
/// before (`base`), what it is here (`mine`) and what it is on the server (`theirs`).

/// Two orders of the same list. What one of them added or took out counts, and who moved
/// things around decides on the order; if both did, it's this device.
List<String> mergeLists(List<String> base, List<String> mine, List<String> theirs) {
  final (had, here, there) = (base.toSet(), mine.toSet(), theirs.toSet());
  return mergeOrder(base, mine, theirs, {
    for (final one in here.union(there))
      if (had.contains(one) ? here.contains(one) && there.contains(one) : true) one,
  });
}

/// The same when it's known already what stays: [keep].
List<String> mergeOrder(
  List<String> base,
  List<String> mine,
  List<String> theirs,
  Set<String> keep,
) {
  final common = base.toSet().intersection(mine.toSet()).intersection(theirs.toSet());
  bool moved(List<String> all) {
    final (now, before) = (all.where(common.contains), base.where(common.contains));
    return now.join('\n') != before.join('\n');
  }

  final (lead, other) = moved(theirs) && !moved(mine) ? (theirs, mine) : (mine, theirs);
  final merged = [...lead.where(keep.contains)];
  final placed = merged.toSet();
  // What only the other one has goes after what it came after there, or at the end if it was.
  final last = other.lastIndexWhere(placed.contains);
  String? before;
  for (final (index, one) in other.indexed) {
    if (keep.contains(one) && placed.add(one)) {
      merged.insert(
        index > last
            ? merged.length
            : before == null
            ? 0
            : merged.indexOf(before) + 1,
        one,
      );
    }
    if (placed.contains(one)) before = one;
  }
  return merged;
}

/// What's called [kind], changed on both; null when it's gone.
Json? mergeData(String kind, {required Json? base, required Json? mine, required Json? theirs}) {
  if (kind == 'book' && (mine == null || theirs == null)) {
    // Thrown away on one of the two; what was added on the other since isn't.
    final left = mine ?? theirs;
    final had = _strings(base?['pages']);
    final added = [
      for (final page in _strings(left?['pages']))
        if (!had.contains(page)) page,
    ];
    return left == null || added.isEmpty ? null : {...left, 'pages': added};
  }
  if (theirs == null) return mine;
  if (mine == null) return null;
  final had = base ?? const {};
  return {
    for (final name in {...theirs.keys, ...mine.keys})
      name: ?switch ((kind, name)) {
        ('book', 'pages') => mergeLists(
          _strings(had[name]),
          _strings(mine[name]),
          _strings(theirs[name]),
        ),
        ('tags', 'words') => mergeLists(
          _strings(had[name]),
          _strings(mine[name]),
          _strings(theirs[name]),
        )..sort(),
        ('palette', 'colors') => _colors(had[name], mine[name], theirs[name]),
        // Both used some of it.
        ('roll', 'used') => math.max(
          _number(mine[name]),
          _number(theirs[name]) + _number(mine[name]) - _number(had[name]),
        ),
        // What was written by hand, and what was read in it: never of two different ones.
        ('entry' || 'routine', 'text') when !same(mine['hand'], had['hand']) => mine[name],
        ('entry' || 'routine', 'text') when !same(theirs['hand'], had['hand']) => theirs[name],
        _ when same(mine[name], had[name]) => theirs[name],
        _ => mine[name],
      },
  };
}

List<String> _strings(Object? all) => [...(all as List<Object?>? ?? const []).cast<String>()];
double _number(Object? value) => (value as num? ?? 0).toDouble();

List<Object?> _colors(Object? base, Object? mine, Object? theirs) {
  List<String> told(Object? all) => [for (final one in all as List<Object?>? ?? const []) '$one'];
  return [
    for (final one in mergeLists(told(base), told(mine), told(theirs)).take(30)) int.parse(one),
  ];
}

/// Whether two pieces of JSON say the same, in whichever order.
bool same(Object? a, Object? b) => switch ((a, b)) {
  (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
    a.length == b.length && a.keys.every((key) => b.containsKey(key) && same(a[key], b[key])),
  (final List<Object?> a, final List<Object?> b) =>
    a.length == b.length &&
        [for (final (index, _) in a.indexed) index].every((i) => same(a[i], b[i])),
  _ => a == b,
};
