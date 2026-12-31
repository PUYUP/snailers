import 'dart:math' as math;

import 'kept_rules.dart' show Json, KeptRules;

/// One time a page of a digital journal was worked on.
typedef PageTime = ({String page, DateTime began, int seconds});

/// Likes come from others: a phone by itself doesn't know how many there are.
const likesNotKnown = -1;

/// What a hobby adds up to, by the copy of the collection on this phone: what the server says to
/// `stats/`, in its words. These are its own rules (`backend/apps/stats/queries.py`); both add
/// up the same day in their tests: `test_offline_cases.py` there, `kept_rules_test.dart` here.
///
/// [everything]: also what comes with snailog PRO.
Json statsOf(
  KeptRules kept,
  Json query, {
  required DateTime now,
  bool everything = true,
  Iterable<PageTime> pages = const [],
}) => _Sums(kept, query, now, everything, [...pages])._all();

/// Days are the person's own. They're written as if at midnight in UTC: none is an hour longer.
typedef _Days = ({DateTime? start, DateTime? end});

typedef _Purchase = ({DateTime day, String currency, int cents, String place});

class _Sums {
  _Sums(this.kept, Json query, this.now, this.everything, this.pages)
    : ahead = Duration(minutes: int.parse('${query['utc_offset'] ?? 0}')),
      asked = (start: _date(query['start']), end: _date(query['end'])) {
    final module = query['module'];
    for (final item in kept.items) {
      if (module != null && item['module'] != module) continue;
      items['${item['id']}'] = item;
    }
    for (final usage in kept.usages) {
      if (usage['reversed_at'] == null) standing.add(usage);
    }
  }

  final KeptRules kept;
  final DateTime now;
  final bool everything;
  final List<PageTime> pages;
  final Duration ahead;
  final _Days asked;
  final items = <String, Json>{};

  /// What was used, but for what was taken back.
  final standing = <Json>[];

  static const _top = 5, _dearest = 10, _tags = 8;

  // ----------------------------------------------------------------------- days ----

  static DateTime? _date(Object? day) {
    if (day == null) return null;
    final at = DateTime.parse('$day');
    return DateTime.utc(at.year, at.month, at.day);
  }

  static DateTime _next(DateTime day, [int days = 1]) =>
      DateTime.utc(day.year, day.month, day.day + days);

  /// What their clock said.
  DateTime _there(DateTime at) => at.toUtc().add(ahead);
  DateTime _dayOf(DateTime at) {
    final there = _there(at);
    return DateTime.utc(there.year, there.month, there.day);
  }

  static bool _within(_Days days, DateTime day) =>
      (days.start == null || !day.isBefore(days.start!)) &&
      (days.end == null || !day.isAfter(days.end!));

  bool _during(_Days days, DateTime at) => _within(days, _dayOf(at));

  static DateTime? _time(Object? written) => written == null ? null : DateTime.parse('$written');

  static String _written(DateTime day) => day.toIso8601String().substring(0, 10);

  static DateTime _monday(DateTime day) => _next(day, 1 - day.weekday);

  // ----------------------------------------------------------------------- rows ----

  Iterable<Json> _creations(_Days days) => items.values.where((item) {
    final at = _time(item['published_at']);
    return item['kind'] == 'creation' && at != null && _during(days, at);
  });

  Iterable<Json> _usages(_Days days) => standing.where(
    (usage) => items.containsKey(usage['creation']) && _during(days, _time(usage['occurred_at'])!),
  );

  /// When something was made, and the minutes it took.
  List<(DateTime, double)> _timed(_Days days) {
    final spent = <(DateTime, double)>[];
    for (final item in items.values) {
      if (item['kind'] != 'creation') continue;
      final own = item['minutes_spent'] as int? ?? 0;
      final live = item['live_session_id'] != null;
      final minutes = own > 0 || !live ? own : item['live_minutes'] as int? ?? 0;
      // What's made live is there from the moment that begins.
      final at = _time(item[live ? 'created_at' : 'published_at']);
      if (minutes > 0 && at != null && _during(days, at)) spent.add((at, minutes.toDouble()));
    }
    final ofPages = <String, (DateTime, int)>{};
    for (final (:page, :began, :seconds) in pages) {
      if (seconds <= 0 || !_during(days, began)) continue;
      ofPages.update(
        page,
        (so) => (began.isBefore(so.$1) ? began : so.$1, so.$2 + seconds),
        ifAbsent: () => (began, seconds),
      );
    }
    return [...spent, for (final (at, seconds) in ofPages.values) (at, seconds / 60)];
  }

  static List<Json> _lots(Json item) => ((item['lots'] as List?) ?? const []).cast<Json>();

  static int? _cents(Object? price) =>
      price == null ? null : (double.parse('$price') * 100).round();

  static String _money(num cents) {
    final whole = _even(cents.toDouble());
    return '${whole ~/ 100}.${'${whole % 100}'.padLeft(2, '0')}';
  }

  /// A half to the even side, as Python does.
  static int _even(double number) {
    final low = number.floor(), rest = number - low;
    return rest > 0.5 || (rest == 0.5 && low.isOdd) ? low + 1 : low;
  }

  late final _bought = <_Purchase>[
    for (final item in items.values)
      for (final lot in _lots(item))
        if (_cents(lot['unit_price']) case final price?)
          (
            day: _date(lot['acquired_on']) ?? _dayOf(_time(lot['created_at'])!),
            currency: '${lot['currency'] ?? ''}',
            cents: price * (lot['units']! as int),
            place: '${lot['place'] ?? ''}',
          ),
  ];

  /// The one they mostly pay in, whatever the period.
  late final String _currency = () {
    final times = <String, int>{};
    for (final one in _bought) {
      times[one.currency] = (times[one.currency] ?? 0) + 1;
    }
    final all = [...times.keys]
      ..sort((a, b) => times[a] == times[b] ? a.compareTo(b) : times[b]! - times[a]!);
    return all.firstOrNull ?? '';
  }();

  // ---------------------------------------------------------------------- costs ----

  /// The pieces of each purchase that went into each usage. For what was used without a
  /// connection it's not known yet: those come from the oldest that has some left.
  late final _from = () {
    final taken = <String, List<(String lot, int pieces)>>{};
    final gone = <(String, Object?), int>{};
    void take(Json usage, String lot, int pieces) {
      (taken['${usage['id']}'] ??= []).add((lot, pieces));
      final at = (lot, usage['part_id']);
      gone[at] = (gone[at] ?? 0) + pieces;
    }

    final open = <Json>[];
    for (final usage in standing) {
      final lots = (usage['lots'] as List?) ?? const [];
      if (lots.isEmpty && usage['quantity'] != null) open.add(usage);
      for (final one in lots.cast<Json>()) {
        if (one['lot'] case final String lot) take(usage, lot, one['quantity']! as int);
      }
    }
    for (final usage in open) {
      final item = kept.item('${usage['material']}');
      if (item == null) continue;
      final each = _parts(item)
          .where((part) => part['id'] == usage['part_id'])
          .fold(0, (sum, part) => sum + (part['per_unit']! as int));
      var left = usage['quantity']! as int;
      for (final lot in _lots(item)) {
        final id = '${lot['id']}';
        final here = (lot['units']! as int) * each - (gone[(id, usage['part_id'])] ?? 0);
        final some = math.min(left, here);
        if (some <= 0) continue;
        take(usage, id, some);
        left -= some;
      }
    }
    return taken;
  }();

  static List<Json> _parts(Json item) => ((item['parts'] as List?) ?? const []).cast<Json>();

  /// What one piece of each purchase in their currency was, in cents.
  late final _pieces = <String, double>{
    for (final item in kept.items)
      if (_parts(item).fold(0, (sum, part) => sum + (part['per_unit'] as int? ?? 0)) case final each
          when each > 0)
        for (final lot in _lots(item))
          if (_cents(lot['unit_price']) case final price? when lot['currency'] == _currency)
            '${lot['id']}': price / each,
  };

  /// What the materials in each creation cost; only those with a priced one are in it.
  Map<String, double> _costs(Iterable<Json> usages) {
    final costs = <String, double>{};
    for (final usage in usages) {
      for (final (lot, pieces) in _from['${usage['id']}'] ?? const <(String, int)>[]) {
        final each = _pieces[lot];
        if (each == null) continue;
        final creation = '${usage['creation']}';
        costs[creation] = (costs[creation] ?? 0) + each * pieces;
      }
    }
    return costs;
  }

  // -------------------------------------------------------------------- answers ----

  static int _byName(Object? a, Object? b) => '$a'.toLowerCase().compareTo('$b'.toLowerCase());

  List<Json> _favourites(List<Json> usages, String kind) {
    final into = <String, Set<Object?>>{}, pieces = <String, int?>{};
    for (final usage in usages) {
      final id = '${usage['material']}';
      if (kept.item(id)?['kind'] != kind) continue;
      (into[id] ??= {}).add(usage['creation']);
      if (usage['quantity'] case final int more) pieces[id] = (pieces[id] ?? 0) + more;
    }
    final all = [...into.keys]
      ..sort((a, b) {
        final more = into[b]!.length - into[a]!.length;
        if (more != 0) return more;
        final most = (pieces[b] ?? 0) - (pieces[a] ?? 0);
        return most != 0 ? most : _byName(kept.item(a)?['name'], kept.item(b)?['name']);
      });
    return [
      for (final id in all.take(_top))
        {'item': kept.named(id), 'creations': into[id]!.length, 'quantity': pieces[id]},
    ];
  }

  List<Json> _dearestOf(Set<String> made) {
    final costs = _costs(standing.where((usage) => made.contains(usage['creation'])));
    final all = [...costs.keys]
      ..sort((a, b) => costs[a] == costs[b] ? a.compareTo(b) : costs[b]!.compareTo(costs[a]!));
    return [
      for (final id in all.take(_dearest))
        if (costs[id]! > 0) {'item': kept.named(id), 'cost': _money(costs[id]!)},
    ];
  }

  Json _all() {
    final (:start, :end) = asked;
    final before = start == null || end == null
        ? null
        : () {
            final length = end.difference(start).inDays + 1;
            return (start: _next(start, -length), end: _next(start, -1));
          }();
    final timed = _timed(asked), made = [..._creations(asked)], used = [..._usages(asked)];
    final bought = [
      for (final one in _bought)
        if (_within(asked, one.day)) one,
    ];
    final own = [
      for (final one in bought)
        if (one.currency == _currency) one,
    ];
    int sum(Iterable<_Purchase> all) => all.fold(0, (sum, one) => sum + one.cents);
    double minutes(List<(DateTime, double)> all) => all.fold(0, (sum, one) => sum + one.$2);

    // Anything done counts as being at it: a creation finished, a material used, going live.
    final moments = [
      for (final item in made) _there(_time(item['published_at'])!),
      for (final at in {for (final usage in used) _time(usage['occurred_at'])!.toUtc()}) _there(at),
      for (final (at, _) in timed) _there(at),
    ];
    final days = <DateTime, int>{}, hours = List.filled(24, 0), weekdays = List.filled(7, 0);
    for (final at in moments) {
      days.update(DateTime.utc(at.year, at.month, at.day), (n) => n + 1, ifAbsent: () => 1);
    }
    for (final at in {for (final at in moments) DateTime.utc(at.year, at.month, at.day, at.hour)}) {
      hours[at.hour]++;
    }
    for (final day in days.keys) {
      weekdays[day.weekday - 1]++;
    }

    final known = [...days.keys, for (final one in bought) one.day]..sort();
    final today = _dayOf(now);
    var first = start ?? known.firstOrNull ?? today;
    final last = end ?? (known.isEmpty || known.last.isBefore(today) ? today : known.last);
    if (last.difference(first).inDays > 3 * 366) {
      // No decades of nothing before it all began.
      final began = known.isEmpty || known.first.isAfter(last) ? last : known.first;
      if (began.isAfter(first)) first = began;
    }

    final waiting = _waiting(), costs = _costs(used);
    final others = <String, int>{}, shops = <String, int>{};
    for (final one in bought) {
      final (all, name) = one.currency == _currency ? (shops, one.place) : (others, one.currency);
      all[name] = (all[name] ?? 0) + one.cents;
    }
    final tags = <String, int>{};
    for (final item in made) {
      for (final tag in {...(item['tags'] as List? ?? const [])}) {
        tags['$tag'] = (tags['$tag'] ?? 0) + 1;
      }
    }
    return {
      'start': _written(first),
      'end': _written(last),
      'minutes': _even(minutes(timed)),
      'minutes_before': before == null ? null : _even(minutes(_timed(before))),
      'timed': timed.length,
      'longest': _even(timed.fold(0, (most, one) => math.max(most, one.$2))),
      'currency': _currency,
      'spent': _money(sum(own)),
      'spent_before': before == null
          ? null
          : _money(
              sum([
                for (final one in _bought)
                  if (one.currency == _currency && _within(before, one.day)) one,
              ]),
            ),
      'spent_other': [
        for (final name in [...others.keys]..sort())
          {'currency': name, 'total': _money(others[name]!)},
      ],
      'purchases': bought.length,
      'shops': [
        if (everything)
          for (final place in [
            ...shops.keys,
          ]..sort((a, b) => shops[a] == shops[b] ? a.compareTo(b) : shops[b]! - shops[a]!))
            {'place': place, 'total': _money(shops[place]!)},
      ],
      'creation_costs': everything
          ? _dearestOf({for (final item in made) '${item['id']}'})
          : const <Object?>[],
      'cost_per_creation': costs.isEmpty
          ? null
          : _money(costs.values.fold(0.0, (sum, one) => sum + one) / costs.length),
      'creations': made.length,
      'creations_before': before == null ? null : _creations(before).length,
      'likes': likesNotKnown,
      'materials': _favourites(used, 'consumable'),
      'tools': _favourites(used, 'durable'),
      'tags': [
        for (final name in ([
          ...tags.keys,
        ]..sort((a, b) => tags[a] == tags[b] ? _byName(a, b) : tags[b]! - tags[a]!)).take(_tags))
          {'name': name, 'count': tags[name]},
      ],
      'active_days': days.length,
      'best_streak': _streak({for (final day in days.keys) _monday(day)}),
      'days': [
        for (final day in [...days.keys]..sort()) {'date': _written(day), 'count': days[day]},
      ],
      'weekdays': weekdays,
      'hours': hours,
      ..._buckets(first, last, timed, own, made),
      'waiting_count': waiting.length,
      'waiting': [for (final item in waiting.take(_top)) kept.named('${item['id']}')],
    };
  }

  /// Materials at hand that were never used, longest first.
  List<Json> _waiting() {
    final used = {for (final usage in standing) usage['material']};
    return [
      for (final item in items.values)
        if (item['kind'] == 'consumable' &&
            item['status'] == 'active' &&
            item['archived'] != true &&
            !used.contains(item['id']))
          item,
    ]..sort((a, b) => _time(a['created_at'])!.compareTo(_time(b['created_at'])!));
  }

  /// The most weeks in a row (given their Mondays).
  static int _streak(Set<DateTime> weeks) {
    var best = 0, run = 0;
    DateTime? last;
    for (final week in [...weeks]..sort()) {
      run = last != null && week == _next(last, 7) ? run + 1 : 1;
      best = math.max(best, run);
      last = week;
    }
    return best;
  }

  Json _buckets(
    DateTime first,
    DateTime last,
    List<(DateTime, double)> timed,
    List<_Purchase> spent,
    List<Json> made,
  ) {
    final days = last.difference(first).inDays + 1;
    final size = switch (days) {
      <= 31 => 'day',
      <= 120 => 'week',
      <= 3 * 366 => 'month',
      _ => 'year',
    };
    DateTime of(DateTime day) => switch (size) {
      'week' => _monday(day),
      'month' => DateTime.utc(day.year, day.month),
      'year' => DateTime.utc(day.year),
      _ => day,
    };
    DateTime after(DateTime start) => switch (size) {
      'week' => _next(start, 7),
      'month' => DateTime.utc(start.year, start.month + 1),
      'year' => DateTime.utc(start.year + 1),
      _ => _next(start),
    };
    final minutes = <DateTime, double>{}, cents = <DateTime, int>{}, count = <DateTime, int>{};
    for (final (at, some) in timed) {
      minutes.update(of(_dayOf(at)), (sum) => sum + some, ifAbsent: () => some);
    }
    for (final one in spent) {
      cents.update(of(one.day), (sum) => sum + one.cents, ifAbsent: () => one.cents);
    }
    for (final item in made) {
      final day = _dayOf(_time(item['published_at'])!);
      count.update(of(day), (n) => n + 1, ifAbsent: () => 1);
    }
    return {
      'bucket': size,
      'buckets': [
        for (var at = of(first); !at.isAfter(last); at = after(at))
          {
            'start': _written(at),
            'minutes': _even(minutes[at] ?? 0),
            'spent': _money(cents[at] ?? 0),
            'creations': count[at] ?? 0,
          },
      ],
    };
  }
}
