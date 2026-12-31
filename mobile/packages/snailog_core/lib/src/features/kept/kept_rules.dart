import 'dart:convert';
import 'dart:math' as math;

import '../../core/uuid.dart';
import '../../i18n/tr.dart';
import '../../core/json.dart';

typedef Json = Map<String, Object?>;

/// An answer: what HTTP calls it, and what's in it.
class Said {
  const Said(this.status, [this.body]);

  final int status;
  final Object? body;

  bool get worked => status < 400;
}

class _Refused implements Exception {
  _Refused(String field, String why)
    : status = 400,
      body = {
        field: [why],
      };
  _Refused.whole(String why) : status = 400, body = [why];
  _Refused.gone() : status = 404, body = {'detail': 'Not found.'};
  _Refused.there() : status = 409, body = {'detail': "There's one with this id already."};

  final int status;
  final Object body;
}

/// One's collection while there's no connection: what the server would say to a request, and
/// what there is after it. These are its own rules (`backend/apps/collection/services.py` and
/// `queries.py`). Both play the same day in their tests, so neither can change alone:
/// `test_offline_cases.py` there, `kept_rules_test.dart` here.
///
/// Things are as the server writes them, in JSON. What it gave isn't changed; what's done
/// here lies on top of it.
class KeptRules {
  KeptRules({this._items = const {}, this._usages = const {}});

  static const _root = '/api/v1/collection/';

  final Map<String, Json> _items, _usages;
  final _changed = <String, Json>{}, _changedUsages = <String, Json>{};

  /// What happened here, oldest first.
  final events = <Json>[];

  // Of what's being done now: how it was before, to put it back if it's refused in the middle.
  final _before = <String, Json?>{}, _beforeUsages = <String, Json?>{};

  Json? item(String id) => _changed[id] ?? _items[id];

  Json? usage(String id) => _changedUsages[id] ?? _usages[id];

  Iterable<Json> get items sync* {
    for (final MapEntry(:key, :value) in _items.entries) {
      yield _changed[key] ?? value;
    }
    for (final MapEntry(:key, :value) in _changed.entries) {
      if (!_items.containsKey(key)) yield value;
    }
  }

  Iterable<Json> get usages sync* {
    for (final MapEntry(:key, :value) in _usages.entries) {
      yield _changedUsages[key] ?? value;
    }
    for (final MapEntry(:key, :value) in _changedUsages.entries) {
      if (!_usages.containsKey(key)) yield value;
    }
  }

  /// The parts of a path behind the collection's own; null when it's about something else.
  static List<String>? _way(String path) => path.startsWith(_root)
      ? [
          for (final part in path.substring(_root.length).split('/'))
            if (part.isNotEmpty) Uri.decodeComponent(part),
        ]
      : null;

  // ---------------------------------------------------------------------- looking ----

  /// Whether [read] has an answer to it.
  static bool canRead(String path) => switch (_way(path)) {
    ['items'] || ['items', _] => true,
    ['items', _, 'history' || 'used-in' || 'materials' || 'use'] => true,
    _ => false,
  };

  /// [happened]: what the server knows that happened to the item with this id.
  Future<Said> read(
    String path,
    Json query, {
    required DateTime now,
    required Future<Iterable<Json>> Function(String item) happened,
  }) async {
    try {
      return switch (_way(path)) {
        ['items'] => _list(query, now),
        ['items', 'count'] => Said(200, {'count': _matching(query, now).length}),
        ['items', final id] => Said(200, _whole(_mine(id), now)),
        ['items', final id, 'history'] => _history(_mine(id), await happened(id), query),
        ['items', final id, 'used-in'] => _usagesOf('material', _mine(id), query),
        ['items', final id, 'materials'] => _usagesOf('creation', _mine(id), query),
        ['items', final id, 'use'] => _useByMonth(_mine(id), query, now),
        _ => throw _Refused.gone(),
      };
    } on _Refused catch (refused) {
      return Said(refused.status, refused.body);
    }
  }

  Json _mine(String id) => item(id) ?? (throw _Refused.gone());

  /// An item as the server shows it by itself.
  Json _whole(Json item, DateTime now) => {...item, 'days_left': _runningLow(now)[item['id']]};

  Iterable<Json> _matching(Json query, DateTime now) {
    final wants = {
      for (final MapEntry(:key, :value) in query.entries)
        if (value != null) key: '$value',
    };
    bool? flag(String name) => switch (wants[name]) {
      'true' => true,
      'false' => false,
      _ => null,
    };
    bool isAsked(String name, bool Function() it) => switch (flag(name)) {
      null => true,
      final asked => asked == it(),
    };
    final low = wants.containsKey('low') ? _runningLow(now) : const <String, int>{};
    final words = wants['q']?.toUpperCase();
    final tag = wants['tag'] == null ? null : _tag(wants['tag']!);
    return items.where((item) {
      final kind = item['kind'], status = item['status'];
      for (final field in const ['module', 'kind', 'status', 'visibility']) {
        if (wants[field] != null && wants[field] != item[field]) return false;
      }
      if (words != null &&
          !'${item['name']}'.toUpperCase().contains(words) &&
          !'${item['description']}'.toUpperCase().contains(words)) {
        return false;
      }
      return (tag == null || (item['tags']! as List).contains(tag)) &&
          item['archived'] == (flag('archived') ?? false) &&
          isAsked('retired', () => _retired.contains(status)) &&
          isAsked('inventory', () => kind != 'creation') &&
          (flag('draft') == null ||
              (kind == 'creation' && flag('draft') == (item['published_at'] == null))) &&
          isAsked('wishlist', () => status == 'wanted' || item['buy_again'] == true) &&
          isAsked('low', () => low.containsKey(item['id'])) &&
          isAsked(
            'usable',
            () =>
                status == 'active' &&
                (kind == 'durable' ||
                    (kind == 'consumable' && _parts(item).any((part) => _count(part) > 0))),
          );
    });
  }

  static const _retired = {'used_up', 'broken', 'lost'};
  static const _onlyByItself = {'lots', 'photos', 'minutes_spent', 'live_minutes'};

  Said _list(Json query, DateTime now) {
    final (rows, next) = _page(_matching(query, now).toList(), 'created_at', query);
    final low = _runningLow(now);
    return Said(200, {
      'next': next,
      'previous': null,
      'results': [
        for (final item in rows)
          {...item, 'days_left': low[item['id']]}
            ..removeWhere((field, _) => _onlyByItself.contains(field)),
      ],
    });
  }

  Said _usagesOf(String side, Json item, Json query) {
    final (rows, next) = _page(
      [
        for (final usage in usages)
          if (usage[side] == item['id']) usage,
      ],
      'occurred_at',
      query,
    );
    return Said(200, {
      'next': next,
      'previous': null,
      'results': [for (final usage in rows) _shownUsage(usage)],
    });
  }

  Json _shownUsage(Json usage) => {
    ...usage,
    'creation': named(usage['creation']! as String),
    'material': named(usage['material']! as String),
  };

  /// An item as others mention it.
  Json named(String id) {
    final it = item(id) ?? const {};
    return {
      'id': id,
      'name': it['name'] ?? '',
      'kind': it['kind'] ?? 'consumable',
      'unit': it['unit'] ?? '',
      'thumbnail': it['cover_photo'],
    };
  }

  Said _history(Json item, Iterable<Json> before, Json query) {
    final rows = <Object?, Json>{
      for (final event in before) event['id']: event,
      for (final event in events)
        if (event['item'] == item['id']) event['id']: event,
    };
    final (some, next) = _page(rows.values.toList(), 'recorded_at', query);
    return Said(200, {
      'next': next,
      'previous': null,
      'results': [
        for (final event in some)
          {...event, 'thumbnail': _coverOfOther(event['payload'])}..remove('item'),
      ],
    });
  }

  /// Of the creation or material that an event mentions.
  Object? _coverOfOther(Object? payload) {
    if (payload is! Map) return null;
    final other = payload['creation'] ?? payload['material'];
    return other is Map ? (item('${other['id']}') ?? const {})['cover_photo'] : null;
  }

  /// How many times it was used each month, from the first to now: at least the last 6, at most
  /// the last 24.
  Said _useByMonth(Json item, Json query, DateTime now) {
    final ahead = Duration(minutes: int.tryParse('${query['utc_offset']}') ?? 0);
    int monthOf(DateTime at) {
      final there = at.toUtc().add(ahead);
      return there.year * 12 + there.month - 1;
    }

    final times = <int, int>{};
    for (final usage in usages) {
      if (usage['material'] != item['id'] || usage['reversed_at'] != null) continue;
      times.update(monthOf(_time(usage['occurred_at'])), (n) => n + 1, ifAbsent: () => 1);
    }
    if (times.isEmpty) return const Said(200, <Object?>[]);
    final last = math.max(monthOf(now), times.keys.reduce(math.max));
    final length = (last - times.keys.reduce(math.min) + 1).clamp(6, 24);
    return Said(200, [
      for (var month = last - length + 1; month <= last; month++)
        {
          'month': '${month ~/ 12}-${'${month % 12 + 1}'.padLeft(2, '0')}-01',
          'times': times[month] ?? 0,
        },
    ]);
  }

  /// Materials that run out soon at the pace they're used, with in about how many days. Used
  /// only once lately says nothing yet.
  Map<String, int> _runningLow(DateTime now) {
    const pace = 90, fewest = 30, soon = 45; // days
    final since = now.subtract(const Duration(days: pace));
    final used = <String, (int units, int times, DateTime first)>{};
    for (final usage in usages) {
      if (usage['quantity'] == null || usage['reversed_at'] != null) continue;
      final at = _time(usage['occurred_at']);
      if (at.isBefore(since)) continue;
      final material = item('${usage['material']}');
      if (material == null ||
          material['kind'] != 'consumable' ||
          material['status'] != 'active' ||
          material['archived'] == true) {
        continue;
      }
      final (units, times, first) = used['${usage['material']}'] ?? (0, 0, at);
      used['${usage['material']}'] = (
        units + (usage['quantity']! as int),
        times + 1,
        at.isBefore(first) ? at : first,
      );
    }
    final low = <String, int>{};
    for (final MapEntry(key: id, value: (units, times, first)) in used.entries) {
      if (times < 2 || units == 0) continue;
      final left = _parts(item(id)!).fold(0, (sum, part) => sum + _count(part));
      final days = math.max(fewest, now.difference(first).inDays);
      final lasts = _rounded(left * days, units);
      if (left > 0 && lasts <= soon) low[id] = math.max(1, lasts);
    }
    return low;
  }

  /// [a] / [b], and a half to the even side, as Python does.
  static int _rounded(int a, int b) {
    final whole = a ~/ b, twice = (a % b) * 2;
    return twice > b || (twice == b && whole.isOdd) ? whole + 1 : whole;
  }

  // ------------------------------------------------------------------------ pages ----

  /// The rows from where [query] says, the newest first, and where the next ones begin. The
  /// place is written as the server writes it: each can go on where the other one stopped.
  (List<Json>, String?) _page(List<Json> rows, String by, Json query) {
    final times = {for (final row in rows) row: _time(row[by])};
    // What came last is first, also of those at the same time.
    final order = {for (final (index, row) in rows.indexed) row: index};
    rows.sort((a, b) {
      final later = times[b]!.compareTo(times[a]!);
      return later != 0 ? later : order[b]!.compareTo(order[a]!);
    });
    var from = 0;
    if (query['cursor'] case final String cursor) {
      final place = Uri.splitQueryString(ascii.decode(base64.decode(cursor)));
      if (place['p'] case final after?) {
        final at = _time(after);
        from = rows.indexWhere((row) => times[row]!.isBefore(at));
        if (from < 0) from = rows.length;
      }
      from += int.parse(place['o'] ?? '0');
    }
    final size = (int.tryParse('${query['page_size']}') ?? 20).clamp(1, 100);
    final some = rows.skip(from).take(size).toList();
    final end = from + some.length;
    if (end >= rows.length) return (some, null);
    var same = end;
    while (same > 0 && times[rows[same - 1]] == times[rows[end]]) {
      same--;
    }
    final place = Uri(
      queryParameters: {
        if (end > same) 'o': '${end - same}',
        if (same > 0) 'p': _written(times[rows[same - 1]]!),
      },
    ).query;
    final cursor = Uri.encodeQueryComponent(base64.encode(ascii.encode(place)));
    return (some, '$phone?cursor=$cursor');
  }

  static DateTime _time(Object? written) => DateTime.parse(written! as String);

  static String _written(DateTime at) => at.toUtc().toIso8601String();

  static String _tag(String name) =>
      name.trim().replaceFirst(RegExp('^#+'), '').trim().toLowerCase();

  // ------------------------------------------------------------------------ doing ----

  /// Whether [write] knows what to do.
  static bool canWrite(String method, String path) => switch ((method, _way(path))) {
    ('POST', ['items'] || ['items', 'drawer']) => true,
    ('POST', ['usages'] || ['usages', _, 'reverse']) => true,
    ('POST', ['items', _, 'lots' || 'parts' || 'adjustments' || 'photos']) => true,
    ('PATCH', ['items' || 'lots' || 'parts' || 'photos', _]) => true,
    ('DELETE', ['photos', _]) => true,
    _ => false,
  };

  /// [body] with names for everything it makes: the same ones here and on the server, so that
  /// what's sent twice is there once, and what's done next can be about it.
  static Json withIds(String method, String path, Json body) {
    List<Json> each(Object? them) => [
      for (final one in (them as List?) ?? const []) {'id': newUuid(), ...one as Json},
    ];
    return switch ((method, _way(path))) {
      ('POST', ['items']) => {
        'id': newUuid(),
        if (body['parts'] case List(isNotEmpty: true)) ...{} else 'part_id': newUuid(),
        ...body,
        if (body['parts'] != null) 'parts': each(body['parts']),
        if (body['materials'] != null) 'materials': each(body['materials']),
        if (body['purchase'] case final Json bought) 'purchase': {'id': newUuid(), ...bought},
      },
      ('POST', ['usages'] || ['items', _, _]) => {'id': newUuid(), ...body},
      _ => body,
    };
  }

  /// Does it. When that isn't possible the answer says why, and nothing has changed.
  /// [aspectRatio]: of the photo that's added.
  Said write(
    String method,
    String path,
    Json body, {
    required DateTime now,
    double aspectRatio = 1,
  }) {
    _from = events.length;
    _before.clear();
    _beforeUsages.clear();
    final act = _Act(now, body['occurred_at'] == null ? now : _time(body['occurred_at']));
    try {
      return switch ((method, _way(path))) {
        ('POST', ['items']) => _createItem(body, act),
        ('POST', ['items', 'drawer']) => _arrange(body, act),
        ('PATCH', ['items', final id]) => _changeItem(_mine(id), body, act),
        ('POST', ['items', final id, 'lots']) => _buy(_mine(id), body, act),
        ('POST', ['items', final id, 'parts']) => _addPart(_mine(id), body, act),
        ('POST', ['items', final id, 'adjustments']) => _adjust(_mine(id), body, act),
        ('POST', ['items', final id, 'photos']) => _addPhoto(_mine(id), body, aspectRatio, act),
        ('PATCH', ['lots', final id]) => _changeLot(id, body, act),
        ('PATCH', ['parts', final id]) => _renamePart(id, body, act),
        ('PATCH', ['photos', final id]) => _changePhoto(id, body, act),
        ('DELETE', ['photos', final id]) => _removePhoto(id, act),
        ('POST', ['usages']) => _use(body, act),
        ('POST', ['usages', final id, 'reverse']) => _takeBack(id, body, act),
        _ => throw _Refused.gone(),
      };
    } on _Refused catch (refused) {
      _put(_before, _changed);
      _put(_beforeUsages, _changedUsages);
      events.length = _from;
      return Said(refused.status, refused.body);
    }
  }

  /// Items that the last [write] changed.
  Iterable<String> get touched => _before.keys;

  int _from = 0;

  /// What happened with the last [write]; nothing when all was like that already. What it was
  /// about comes first, not what came with it.
  Iterable<Json> get lately {
    final these = events.skip(_from).toList();
    return [
      ...these.where((event) => event['type'] != 'updated'),
      ...these.where((event) => event['type'] == 'updated'),
    ];
  }

  static void _put(Map<String, Json?> before, Map<String, Json> changed) {
    for (final MapEntry(:key, :value) in before.entries) {
      value == null ? changed.remove(key) : changed[key] = value;
    }
  }

  /// The item to write in: a copy of its own.
  Json _open(String id) {
    if (!_before.containsKey(id)) {
      final now = item(id)!;
      _before[id] = _changed[id];
      _changed[id] = copyOfJson(now) as Json;
    }
    return _changed[id]!;
  }

  static List<Json> _parts(Json item) => (item['parts']! as List).cast<Json>();
  static List<Json> _lots(Json item) => (item['lots']! as List).cast<Json>();
  static List<Json> _photos(Json item) => (item['photos']! as List).cast<Json>();
  static int _count(Json part) => part['quantity']! as int;

  static String _text(Json body, String field) => '${body[field] ?? ''}'.trim();

  void _event(Json item, String type, Json payload, _Act act) {
    item['updated_at'] = _written(act.now);
    events.add({
      'id': newUuid(),
      'item': item['id'],
      'type': type,
      'payload': payload,
      'occurred_at': _written(act.at),
      'recorded_at': _written(act.now),
    });
  }

  /// The item that [field] with this id belongs to, and it itself.
  (Json, Json) _within(String field, String id) {
    for (final item in items) {
      for (final one in (item[field]! as List).cast<Json>()) {
        if (one['id'] == id) {
          final mine = _open('${item['id']}');
          return (mine, (mine[field]! as List).cast<Json>().firstWhere((it) => it['id'] == id));
        }
      }
    }
    throw _Refused.gone();
  }

  // ------------------------------------------------------------------------ items ----

  Said _createItem(Json body, _Act act) {
    final id = '${body['id']}', kind = '${body['kind']}', creation = kind == 'creation';
    if (item(id) != null) throw _Refused.there();
    final materials = ((body['materials'] as List?) ?? const []).cast<Json>();
    final parts = ((body['parts'] as List?) ?? const []).cast<Json>();
    for (final used in materials) {
      final material = item('${used['material']}');
      if (material == null) {
        throw _Refused('materials', tr('One of the materials doesn’t exist.'));
      }
      if (used['part'] != null && !_parts(material).any((it) => it['id'] == used['part'])) {
        throw _Refused(
          'materials',
          tr('{material}: that design doesn’t exist.', {'material': material['name']}),
        );
      }
    }
    final status = '${body['status'] ?? 'active'}';
    if (creation && status != 'active') {
      throw _Refused('status', tr('A creation can’t be on a wishlist.'));
    }
    if (kind != 'consumable' && parts.isNotEmpty) {
      throw _Refused('parts', tr('Only consumable items can be broken down into parts.'));
    }
    _onlyCreations(kind, body);
    if (!creation && materials.isNotEmpty) {
      throw _Refused('materials', tr('Only creations are made from materials.'));
    }
    final made = <String, Object?>{
      'id': id,
      'module': body['module'] ?? 'journaling',
      'kind': kind,
      'name': _text(body, 'name'),
      'description': _text(body, 'description'),
      'unit': _text(body, 'unit'),
      'status': status,
      'visibility': body['visibility'] ?? 'private',
      'shared_acquisition_fields': body['shared_acquisition_fields'] ?? <Object?>[],
      'tags': _tags(body['tags']),
      'parts': <Object?>[
        if (parts.isEmpty)
          <String, Object?>{
            'id': body['part_id'] ?? newUuid(),
            'name': '',
            'per_unit': 1,
            'quantity': creation ? 1 : 0,
            'is_default': true,
          },
        for (final part in parts)
          <String, Object?>{
            'id': part['id'] ?? newUuid(),
            'name': _text(part, 'name'),
            'per_unit': part['per_unit'] ?? 1,
            'quantity': 0,
            'is_default': false,
          },
      ],
      'cover_photo': null,
      'cover_aspect_ratio': null,
      'archived': false,
      'sensitive': body['sensitive'] ?? false,
      'published_at': creation ? _written(act.at) : null,
      'pack': _text(body, 'pack'),
      'buy_again': false,
      'days_left': null,
      'times_used': 0,
      'live_session_id': null,
      'share_url': null,
      'created_at': _written(act.now),
      'updated_at': _written(act.now),
      'lots': <Object?>[],
      'photos': <Object?>[],
      'minutes_spent': body['minutes_spent'] ?? 0,
      'live_minutes': 0,
    };
    _before[id] = null;
    _changed[id] = made;
    _event(made, 'created', {
      'module': made['module'],
      'kind': kind,
      'name': made['name'],
      'parts': [
        for (final part in parts) {'name': _text(part, 'name'), 'per_unit': part['per_unit'] ?? 1},
      ],
      'tags': made['tags'],
    }, act);
    for (final used in materials) {
      try {
        _useMaterial(made, item('${used['material']}')!, used, act);
      } on _Refused catch (refused) {
        final name = item('${used['material']}')!['name'];
        throw _Refused('materials', '$name: ${_firstOf(refused.body)}');
      }
    }
    if (body['purchase'] case final Json bought) _buy(made, bought, act);
    return Said(201, _whole(made, act.now));
  }

  static void _onlyCreations(String kind, Json body) {
    if (kind == 'creation') return;
    if ((body['minutes_spent'] ?? 0) != 0) {
      throw _Refused('minutes_spent', tr('Only creations take time to make.'));
    }
    if ('${body['pack'] ?? ''}'.isNotEmpty) {
      throw _Refused('pack', tr('Only creations have a washi pack.'));
    }
  }

  static String _firstOf(Object? body) => switch (body) {
    Map(values: Iterable(isNotEmpty: true, :final first)) => _firstOf(first),
    List(isNotEmpty: true, :final first) => _firstOf(first),
    _ => '$body',
  };

  static List<Object?> _tags(Object? names) => {
    for (final name in (names as List?) ?? const [])
      if (_tag('$name') case final tag when tag.isNotEmpty) tag,
  }.toList()..sort();

  Said _changeItem(Json before, Json body, _Act act) {
    final kind = '${before['kind']}', creation = kind == 'creation';
    if (body['status'] == 'wanted' && before['status'] != 'wanted') {
      if (creation) throw _Refused('status', tr('A creation can’t be on a wishlist.'));
      if (_lots(before).isNotEmpty) {
        throw _Refused('status', tr('You already bought this, so it’s not wanted.'));
      }
    }
    _onlyCreations(kind, body);
    if (creation && body['buy_again'] == true) {
      throw _Refused('buy_again', tr('A creation can’t be on a wishlist.'));
    }
    final item = _open('${before['id']}');
    _change(item, body, act);
    return Said(200, _whole(item, act.now));
  }

  static const _texts = {'name', 'description', 'unit', 'pack'};
  static const _fields = [
    'name',
    'description',
    'unit',
    'status',
    'visibility',
    'shared_acquisition_fields',
    'sensitive',
    'minutes_spent',
    'pack',
    'buy_again',
    'archived',
  ];

  void _change(Json item, Json body, _Act act) {
    final changes = <String, Object?>{};
    void set(String field, Object? value) {
      if (jsonEncode(item[field]) == jsonEncode(value)) return;
      changes[field] = {'old': item[field], 'new': value};
      item[field] = value;
    }

    for (final field in _fields) {
      if (!body.containsKey(field)) continue;
      set(field, _texts.contains(field) ? _text(body, field) : body[field]);
    }
    if (body['tags'] != null) {
      item['tags'] = [...(item['tags']! as List).cast<String>()]..sort();
      set('tags', _tags(body['tags']));
    }
    if (changes.isEmpty) return;
    // Its page is there once the server knows about it.
    if (item['visibility'] == 'private' || item['archived'] == true) item['share_url'] = null;
    _event(item, 'updated', {'changes': changes}, act);
  }

  /// What others see of the materials and tools. Which come first isn't in the copy: only the
  /// server and my own page need to know.
  Said _arrange(Json body, _Act act) {
    Iterable<String> those(String name) => ((body[name] as List?) ?? const []).cast<String>();
    for (final id in [...those('add'), ...those('remove'), ...those('favorites')]) {
      if (_mine(id)['kind'] == 'creation') throw _Refused.gone();
    }
    for (final (name, seen) in const [('add', 'public'), ('remove', 'private')]) {
      for (final id in those(name)) {
        if (_mine(id)['visibility'] != seen) _change(_open(id), {'visibility': seen}, act);
      }
    }
    return const Said(204);
  }

  // ------------------------------------------------------------------------- lots ----

  Said _buy(Json it, Json body, _Act act) {
    if (it['kind'] == 'creation') {
      throw _Refused.whole(tr('Creations are made, not bought.'));
    }
    final item = _open('${it['id']}');
    if (_lots(item).any((lot) => lot['id'] == body['id'])) throw _Refused.there();
    if (item['status'] == 'wanted') _change(item, {'status': 'active'}, act);
    if (item['buy_again'] == true) _change(item, {'buy_again': false}, act);
    final units = (body['units'] ?? 1) as int;
    final lot = <String, Object?>{
      'id': body['id'] ?? newUuid(),
      'units': units,
      'acquired_on': body['acquired_on'],
      'unit_price': _price(body['unit_price']),
      for (final field in const ['currency', 'place', 'place_url', 'reason', 'notes'])
        field: _lotText(body, field),
      'created_at': _written(act.now),
    };
    (item['lots']! as List).add(lot);
    _sortLots(item);
    final added = <Object?>[];
    if (item['kind'] != 'durable') {
      for (final part in _parts(item)) {
        final more = units * (part['per_unit']! as int);
        part['quantity'] = _count(part) + more;
        added.add({'part': part['name'], 'quantity': more});
      }
    }
    _event(item, 'acquired', {
      'lot': lot['id'],
      'units': units,
      'added': added,
      for (final field in _lotFields)
        if (lot[field] case final value? when value != '' && value != '0.00') field: value,
    }, act);
    _syncStatus(item, act, added: true);
    return Said(201, {...lot});
  }

  static const _lotFields = [
    'acquired_on',
    'unit_price',
    'currency',
    'place',
    'place_url',
    'reason',
    'notes',
  ];

  static String _lotText(Json body, String field) =>
      field == 'currency' ? _text(body, field).toUpperCase() : _text(body, field);

  static String? _price(Object? price) =>
      price == null ? null : double.parse('$price').toStringAsFixed(2);

  /// The oldest first; those without a date last.
  static void _sortLots(Json item) => (item['lots']! as List).cast<Json>().sort((a, b) {
    final (one, other) = (a['acquired_on'] as String?, b['acquired_on'] as String?);
    if (one != other) {
      if (one == null) return 1;
      if (other == null) return -1;
      return one.compareTo(other);
    }
    return _time(a['created_at']).compareTo(_time(b['created_at']));
  });

  Said _changeLot(String id, Json body, _Act act) {
    final (item, lot) = _within('lots', id);
    final changes = <String, Object?>{};
    for (final field in _lotFields) {
      if (!body.containsKey(field)) continue;
      final value = switch (field) {
        'acquired_on' => body[field],
        'unit_price' => _price(body[field]),
        _ => _lotText(body, field),
      };
      if (value == lot[field]) continue;
      changes[field] = {'old': lot[field], 'new': value};
      lot[field] = value;
    }
    if (changes.isNotEmpty) {
      _sortLots(item);
      _event(item, 'lot_updated', {'lot': id, 'changes': changes}, act);
    }
    return Said(200, {...lot});
  }

  // ------------------------------------------------------------------------ usage ----

  Said _use(Json body, _Act act) {
    final creation = _mine('${body['creation']}'), material = _mine('${body['material']}');
    if (body['part'] != null && !_parts(material).any((it) => it['id'] == body['part'])) {
      throw _Refused.gone();
    }
    return Said(201, _shownUsage(_useMaterial(creation, material, body, act)));
  }

  Json _useMaterial(Json creation, Json material, Json body, _Act act) {
    if (usage('${body['id']}') != null) throw _Refused.there();
    if (creation['kind'] != 'creation') {
      throw _Refused('creation', tr('Materials can only be used in a creation.'));
    }
    if (material['id'] == creation['id']) {
      throw _Refused('material', tr('A creation can’t be made from itself.'));
    }
    if (material['module'] != creation['module']) {
      throw _Refused(
        'material',
        tr('{material} belongs to another hobby than {creation}.', {
          'material': material['name'],
          'creation': creation['name'],
        }),
      );
    }
    if (material['status'] != 'active') {
      final status = switch (material['status']) {
        'used_up' => tr('Used up'),
        'broken' => tr('Broken'),
        'lost' => tr('Lost'),
        _ => tr('Wishlist'),
      };
      throw _Refused('material', tr('This item is {status}.', {'status': status}));
    }
    if (_isMadeFrom('${material['id']}', '${creation['id']}')) {
      throw _Refused(
        'material',
        tr('{material} is itself made from {creation}.', {
          'material': material['name'],
          'creation': creation['name'],
        }),
      );
    }
    final quantity = body['quantity'] as int?;
    String? partId;
    if (material['kind'] == 'durable') {
      if (quantity != null || body['part'] != null) {
        throw _Refused('quantity', tr('Durable items are used without a quantity.'));
      }
    } else {
      final parts = _parts(material);
      if (body['part'] == null && parts.length != 1) {
        throw _Refused('part', tr('Choose which part of this item was used.'));
      }
      partId = '${body['part'] ?? parts.single['id']}';
      if (quantity == null || quantity < 1) {
        throw _Refused('quantity', tr('Enter how many were used.'));
      }
    }
    final it = _open('${material['id']}'), into = _open('${creation['id']}');
    final part = partId == null ? null : _parts(it).firstWhere((one) => one['id'] == partId);
    if (part != null) _take(it, part, quantity!);
    final id = '${body['id'] ?? newUuid()}', at = _written(act.at);
    _beforeUsages.putIfAbsent(id, () => null);
    final made = _changedUsages[id] = {
      'id': id,
      'creation': into['id'],
      'material': it['id'],
      'part_id': partId,
      'part_name': part?['name'],
      'quantity': quantity,
      'lots': const <Object?>[], // which purchase they're from is for the server to say
      'note': _text(body, 'note'),
      'occurred_at': at,
      'recorded_at': _written(act.now),
      'reversed_at': null,
      'reversal_note': null,
    };
    it['times_used'] = (it['times_used']! as int) + 1;
    final about = {'usage': id, 'part': part?['name'], 'quantity': quantity};
    _event(it, 'used', {...about, 'creation': _reference(into)}, act);
    _event(into, 'material_added', {...about, 'material': _reference(it)}, act);
    _syncStatus(it, act);
    return made;
  }

  static Json _reference(Json item) => {'id': item['id'], 'name': item['name']};

  static void _take(Json item, Json part, int quantity) {
    if (_count(part) < quantity) {
      throw _Refused(
        'quantity',
        tr('Only {left} left of {part}; can’t use {quantity}.', {
          'left': _count(part),
          'part': part['name'] == '' ? item['name'] : part['name'],
          'quantity': quantity,
        }),
      );
    }
    part['quantity'] = _count(part) - quantity;
  }

  /// Whether [ancestor] is one of the item's materials, or one of theirs.
  bool _isMadeFrom(String item, String ancestor) {
    var those = {item};
    final seen = <String>{};
    while (those.isNotEmpty) {
      seen.addAll(those);
      those = {
        for (final usage in usages)
          if (usage['reversed_at'] == null &&
              those.contains(usage['creation']) &&
              !seen.contains(usage['material']))
            '${usage['material']}',
      };
      if (those.contains(ancestor)) return true;
    }
    return false;
  }

  Said _takeBack(String id, Json body, _Act act) {
    final was = usage(id) ?? (throw _Refused.gone());
    if (was['reversed_at'] != null) {
      throw _Refused.whole(tr('This usage was already undone.'));
    }
    _beforeUsages.putIfAbsent(id, () => _changedUsages[id]);
    final note = _text(body, 'note');
    final back = _changedUsages[id] = {
      ...was,
      'reversed_at': _written(act.at),
      'reversal_note': note,
    };
    final it = _open('${was['material']}'), from = _open('${was['creation']}');
    for (final part in _parts(it)) {
      if (part['id'] == was['part_id']) {
        part['quantity'] = _count(part) + (was['quantity']! as int);
      }
    }
    it['times_used'] = (it['times_used']! as int) - 1;
    final about = {
      'usage': id,
      'part': was['part_name'],
      'quantity': was['quantity'],
      'note': note,
    };
    _event(it, 'usage_reversed', {...about, 'creation': _reference(from)}, act);
    _event(from, 'usage_reversed', {...about, 'material': _reference(it)}, act);
    _syncStatus(it, act, added: true);
    return Said(200, _shownUsage(back));
  }

  // ------------------------------------------------------------------------ stock ----

  Said _adjust(Json before, Json body, _Act act) {
    final parts = _parts(before);
    final id = body['part'] ?? (parts.length == 1 ? parts.single['id'] : null);
    if (!parts.any((part) => part['id'] == id)) throw _Refused.gone();
    if (before['kind'] == 'durable') {
      throw _Refused.whole(tr('Durable items have no stock; set their status instead.'));
    }
    if (before['kind'] == 'creation') {
      throw _Refused.whole(tr('A creation always exists exactly once; its stock can’t change.'));
    }
    final delta = body['delta']! as int, reason = '${body['reason'] ?? 'adjusted'}';
    if (delta == 0 || (reason == 'lost' && delta > 0)) {
      throw _Refused('delta', tr('Enter how many to add (+) or remove (-).'));
    }
    final item = _open('${before['id']}');
    final part = _parts(item).firstWhere((part) => part['id'] == id);
    delta > 0 ? part['quantity'] = _count(part) + delta : _take(item, part, -delta);
    _event(item, 'stock_adjusted', {
      'part': part['name'],
      'delta': delta,
      'reason': reason,
      'note': _text(body, 'note'),
    }, act);
    _syncStatus(item, act, added: delta > 0);
    return Said(200, {...part});
  }

  /// A material whose last one just went is used up, and one that got some back is in use
  /// again. Taking from what somebody called used up themselves doesn't bring it back.
  void _syncStatus(Json item, _Act act, {bool added = false}) {
    if (item['kind'] != 'consumable') return;
    final left = _parts(item).any((part) => _count(part) > 0);
    final status = switch (item['status']) {
      'active' when !left => 'used_up',
      'used_up' when left && added => 'active',
      _ => null,
    };
    if (status == null) return;
    final changes = {
      'status': {'old': item['status'], 'new': status},
    };
    item['status'] = status;
    _event(item, 'updated', {'changes': changes, 'automatic': true}, act);
  }

  // ---------------------------------------------------------------------- designs ----

  Said _addPart(Json before, Json body, _Act act) {
    if (before['kind'] != 'consumable') {
      throw _Refused('name', tr('Only consumable items have designs.'));
    }
    final item = _open('${before['id']}'), parts = _parts(item);
    final name = _text(body, 'name'), perUnit = (body['per_unit'] ?? 1) as int;
    Json part;
    if (parts case [final whole] when whole['is_default'] == true) {
      // It's the first design from now on. Not when something happened to it as a whole.
      if (_count(whole) != 0 ||
          _lots(item).isNotEmpty ||
          usages.any((usage) => usage['part_id'] == whole['id'])) {
        throw _Refused(
          'name',
          tr('This item is counted as a whole and already has stock history.'),
        );
      }
      part = whole..addAll({'name': name, 'per_unit': perUnit, 'is_default': false});
    } else {
      if (parts.any((part) => part['id'] == body['id'])) throw _Refused.there();
      part = {
        'id': body['id'] ?? newUuid(),
        'name': name,
        'per_unit': perUnit,
        'quantity': 0,
        'is_default': false,
      };
      (item['parts']! as List).add(part);
    }
    for (final lot in _lots(item)) {
      part['quantity'] = _count(part) + (lot['units']! as int) * perUnit;
    }
    _event(item, 'part_added', {
      'part': name,
      'per_unit': perUnit,
      'quantity': part['quantity'],
    }, act);
    _syncStatus(item, act, added: _count(part) > 0);
    return Said(201, {...part});
  }

  Said _renamePart(String id, Json body, _Act act) {
    final (item, part) = _within('parts', id);
    if (part['is_default'] == true) {
      throw _Refused('name', tr('This item has no designs to rename.'));
    }
    final old = part['name'], name = _text(body, 'name');
    if (name != old) {
      part['name'] = name;
      _event(item, 'part_renamed', {'old': old, 'new': name}, act);
    }
    return Said(200, {...part});
  }

  // ----------------------------------------------------------------------- photos ----

  /// Where a photo is that only this phone has: for `KeptPicture`.
  static String addressOf(String photo, {bool small = false}) =>
      '$phone$photo#$photo${small ? '_thumb' : ''}';

  static const phone = 'https://phone/';

  Said _addPhoto(Json before, Json body, double aspectRatio, _Act act) {
    final item = _open('${before['id']}'), id = '${body['id']}';
    if (_photos(item).any((photo) => photo['id'] == id)) throw _Refused.there();
    final photo = <String, Object?>{
      'id': id,
      'image': addressOf(id),
      'thumbnail': addressOf(id, small: true),
      'aspect_ratio': aspectRatio,
      'caption': _text(body, 'caption'),
      'position': _photos(item).length,
      'created_at': _written(act.now),
    };
    (item['photos']! as List).add(photo);
    _cover(item);
    _event(item, 'photo_added', {'photo': id, 'caption': photo['caption']}, act);
    return Said(201, {...photo});
  }

  static void _cover(Json item) {
    final cover = _photos(item).firstOrNull;
    item['cover_photo'] = cover?['thumbnail'];
    item['cover_aspect_ratio'] = cover?['aspect_ratio'];
  }

  static void _number(Json item) {
    for (final (index, photo) in _photos(item).indexed) {
      photo['position'] = index;
    }
    _cover(item);
  }

  Said _changePhoto(String id, Json body, _Act act) {
    final (item, photo) = _within('photos', id);
    final changes = <String, Object?>{};
    if (body['caption'] != null && _text(body, 'caption') != photo['caption']) {
      changes['caption'] = {'old': photo['caption'], 'new': _text(body, 'caption')};
      photo['caption'] = _text(body, 'caption');
    }
    if (body['position'] case final int asked) {
      final photos = item['photos']! as List;
      final old = photos.indexOf(photo), place = asked.clamp(0, photos.length - 1);
      if (place != old) {
        photos.insert(place, photos.removeAt(old));
        _number(item);
        changes['position'] = {'old': old, 'new': place};
      }
    }
    if (changes.isNotEmpty) {
      _event(item, 'photo_updated', {'photo': id, 'changes': changes}, act);
    }
    return Said(200, {...photo});
  }

  Said _removePhoto(String id, _Act act) {
    final (item, photo) = _within('photos', id);
    _event(item, 'photo_removed', {'photo': id, 'caption': photo['caption']}, act);
    (item['photos']! as List).remove(photo);
    _number(item);
    return const Said(204);
  }
}

/// When something is done: by the phone's clock, and when that is written down.
class _Act {
  const _Act(this.now, this.at);

  final DateTime now, at;
}
