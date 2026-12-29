import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart';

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
    final rules = KeptRules(items: byId('items'), usages: byId('usages'));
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
    expect(jsonEncode(copy), before, reason: 'what the server gave stays as it was');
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
