import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart';
import 'package:snailog_core/src/features/kept/kept_stats.dart';

/// An answer without what's different each time: addresses, and seconds. As `plain` in the
/// server's `test_offline_cases.py`.
Object? plain(Object? value, [String key = '']) => switch (value) {
  Map() => {
    for (final entry in value.entries)
      if (entry.key != 'updated_at') '${entry.key}': plain(entry.value, '${entry.key}'),
  },
  List() when key == 'tags' => [...value.cast<String>()]..sort(),
  List() => [for (final one in value) plain(one, key)],
  String() when _addresses.contains(key) => 'there',
  String() when _time.hasMatch(value) => DateTime.parse(
    value,
  ).toUtc().toIso8601String().substring(0, 16),
  _ => value,
};

const _addresses = {'image', 'thumbnail', 'cover_photo', 'share_url', 'next'};
final _time = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[.\d]*(Z|[+-]\d\d:\d\d)$');

/// What only the server can say, or says in other words.
Object? comparable(Object? value, {bool refused = false}) => switch (value) {
  Map() => {
    for (final entry in value.entries)
      if (!_own.contains(entry.key) && !(entry.key == 'lots' && value.containsKey('reversed_at')))
        entry.key: comparable(entry.value, refused: refused),
  },
  List() => [for (final one in value) comparable(one, refused: refused)],
  String() when refused => value.toLowerCase().replaceAll('’', "'"),
  _ => value,
};

/// Its page on the web. Which purchase something was taken from is left out above.
const _own = {'share_url', 'previous'};

void main() {
  final cases = jsonDecode(File('test/support/offline_cases.json').readAsStringSync()) as Json;
  final copy = cases['copy']! as Json;
  Map<String, Json> byId(String name) => {
    for (final row in (copy[name]! as List).cast<Json>()) '${row['id']}': row,
  };

  /// Each request a minute later, as it was on the server.
  DateTime at(Json step) => DateTime.parse('${step['at']}:00Z');

  test('the phone says what the server says', () async {
    final before = jsonEncode(copy);

    /// What "My stats" says, with the likes left out: those come from others.
    void adds(KeptRules rules, String name) {
      for (final step in (cases[name]! as List).cast<Json>()) {
        final query = {'module': 'journaling', ...step['query']! as Json};
        final mine = plain(statsOf(rules, query, now: at(step)))! as Json;
        final its = {...step['answer']! as Json}..remove('likes');
        mine.remove('likes');
        if (name == 'stats_later') {
          // The clock of the server's test goes on between what's used at once.
          for (final answer in [mine, its]) {
            answer['days'] = [
              for (final day in (answer['days']! as List).cast<Json>()) day['date'],
            ];
          }
        }
        expect(mine, its, reason: '$name: $query');
      }
    }

    final rules = KeptRules(items: byId('items'), usages: byId('usages'));
    adds(rules, 'stats');
    final events = byId('events').values;
    var number = 0;
    for (final step in (cases['steps']! as List).cast<Json>()) {
      final path = '/api/v1/collection${step['path']}', method = '${step['method']}';
      final why = '${++number}. $method ${step['path']} ${step['query'] ?? step['body'] ?? ''}';
      final Said said;
      if (method == 'GET') {
        said = await rules.read(
          path,
          (step['query'] as Json?) ?? const {},
          now: at(step),
          happened: (item) async => events.where((event) => event['item'] == item),
        );
      } else {
        expect(KeptRules.canWrite(method, path), isTrue, reason: why);
        said = rules.write(
          method,
          path,
          (step['body'] as Json?) ?? const {},
          now: at(step),
          aspectRatio: (step['aspect_ratio'] as num? ?? 1).toDouble(),
        );
      }
      expect(said.status, step['status'], reason: '$why: ${jsonEncode(said.body)}');
      if (said.status == 404) continue;
      final (mine, its) = (plain(said.body), step['answer']);
      expect(
        _withoutEventIds(comparable(mine, refused: said.status == 400)),
        _withoutEventIds(comparable(its, refused: said.status == 400)),
        reason: why,
      );
    }
    expect(number, greaterThan(150));
    adds(rules, 'stats_later');
    expect(jsonEncode(copy), before, reason: 'what the server gave stays as it was');
  });

  test('time made live and on pages counts too', () {
    Json creation(String id, String made, Json more) => {
      'id': id,
      'module': 'journaling',
      'kind': 'creation',
      'name': id,
      'published_at': null,
      'created_at': made,
      ...more,
    };
    final kept = KeptRules(
      items: {
        // Never finished: the time went into it all the same.
        'live': creation('live', '2026-12-29T23:30:00Z', {
          'live_session_id': 's',
          'live_minutes': 48,
          'minutes_spent': 0,
        }),
        'written': creation('written', '2026-12-01T01:00:00Z', {
          'live_session_id': 't',
          'live_minutes': 10,
          'minutes_spent': 20,
          'published_at': '2026-12-01T02:00:00Z',
        }),
      },
    );
    final began = DateTime.utc(2026, 12, 30, 5);
    final pages = [
      (page: 'p', began: began.add(const Duration(days: 1)), seconds: 1200),
      (page: 'p', began: began, seconds: 600),
      (page: 'old', began: DateTime.utc(2025), seconds: 600),
      (page: 'looked at', began: began, seconds: 0),
    ];
    final said = statsOf(
      kept,
      {'module': 'journaling', 'start': '2026-12-01', 'end': '2026-12-31', 'utc_offset': 420},
      now: DateTime.utc(2026, 12, 31),
      pages: pages,
    );
    expect((said['minutes'], said['timed'], said['longest']), (48 + 20 + 30, 3, 48));
    // Half past eleven in Greenwich is the next morning here.
    expect(
      [for (final day in (said['days']! as List).cast<Json>()) day['date']],
      ['2026-12-01', '2026-12-30'],
    );
    expect(said['creations'], 1);
    expect(said['minutes_before'], 0);
  });
}

/// The server and the phone each call what happens by a name of their own.
Object? _withoutEventIds(Object? value) => switch (value) {
  Map() => {
    for (final entry in value.entries)
      if (entry.key != 'id' || !value.containsKey('payload'))
        entry.key: _withoutEventIds(entry.value),
  },
  List() => [for (final one in value) _withoutEventIds(one)],
  _ => value,
};
