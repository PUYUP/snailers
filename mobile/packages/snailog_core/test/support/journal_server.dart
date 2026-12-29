import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:snailog_api/api_v1.dart';

typedef Json = Map<String, Object?>;

/// The journal part of the server, in memory: enough of it to test the app without one. The
/// real thing is tested in `backend/tests/test_journal.py`, and `journal_keeper_test.dart`
/// can run against it.
class PretendServer implements HttpClientAdapter {
  int revision = 0;
  int calls = 0;
  bool offline = false;

  /// Names of files the storage doesn't take or give, with what it says to them.
  final Map<String, int> sour = {};

  /// How many pages go in one answer.
  int pagesAtOnce = 20;

  /// By `kind id`: revision, and what it is; null for gone.
  final Map<String, (int, Json?)> kept = {};
  final Map<String, (int, Json, Map<String, Json>)> pages = {};
  final Map<String, Uint8List> files = {};
  final List<Json> pageWrites = [];
  final Map<String, Map<String, Json>> recordings = {};

  /// The seconds in pieces of recordings.
  final Map<String, int> times = {};

  late final Dio dio = Dio(BaseOptions(baseUrl: 'http://pretend'))..httpClientAdapter = this;
  late final JournalClient client = JournalClient(dio);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (offline) throw DioException.connectionError(requestOptions: options, reason: 'offline');
    final sent = [
      if (requestStream != null)
        for (final part in await requestStream.toList()) ...part,
    ];
    final path = options.uri.path;
    if (path.startsWith('/files/')) {
      final name = path.split('/').last;
      if (sour[name] case final status?) return ResponseBody.fromString('no', status);
      if (options.method == 'PUT') files[name] = Uint8List.fromList(sent);
      return ResponseBody.fromBytes(options.method == 'PUT' ? [] : files[name]!, 200);
    }
    final body = sent.isEmpty ? const <String, Object?>{} : jsonDecode(utf8.decode(sent)) as Json;
    final (status, answer) = _answer(options, path.split('/').skip(4).toList(), body);
    return ResponseBody.fromString(
      jsonEncode(answer),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  (int, Object?) _answer(RequestOptions options, List<String> path, Json body) => switch ((
    options.method,
    path,
  )) {
    ('GET', ['changes', _]) => (200, _news(int.parse('${options.uri.queryParameters['after']}'))),
    ('POST', ['changes', _]) => (
      200,
      {
        'changes': [for (final one in body['changes']! as List<Object?>) _keep(one! as Json)],
      },
    ),
    ('GET', ['pages', _]) => () {
      final keys = options.uri.queryParameters['keys']!.split(',');
      return (
        200,
        {
          'pages': [for (final key in keys.where(pages.containsKey).take(pagesAtOnce)) _page(key)],
          'missing': [
            for (final key in keys)
              if (!pages.containsKey(key)) key,
          ],
        },
      );
    }(),
    ('GET', ['pages', final key, _]) =>
      pages.containsKey(key) ? (200, _page(key)) : (404, {'detail': 'Not found.'}),
    ('PUT', ['pages', final key, _]) => (200, _write(key, body)),
    ('GET', ['pictures', _]) => (
      200,
      {
        'pictures': [
          for (final name in options.uri.queryParameters['names']!.split(','))
            if (files[name] case final file?)
              {'name': name, 'url': 'http://pretend/files/$name', 'size': file.length},
        ],
      },
    ),
    ('POST', ['pictures', _]) => (
      201,
      {
        'pictures': [
          for (final one in (body['pictures']! as List<Object?>).cast<Json>())
            {
              'name': one['name'],
              'url': 'http://pretend/files/${one['name']}',
              'token': one['name'],
            },
        ],
      },
    ),
    ('POST', ['pictures', 'kept', _]) => () {
      for (final token in body['tokens']! as List<Object?>) {
        if (files['$token'] == null || refused.contains(token)) {
          return (400, {'pictures': 'This isn’t a picture we can keep.'});
        }
        kept['picture $token'] = (++revision, {});
      }
      return (204, null);
    }(),
    ('PUT', ['recordings', final page, final key, _]) => () {
      (recordings[page] ??= {}).putIfAbsent(key, () => body);
      return (204, null);
    }(),
    ('GET', ['times', _]) => (
      200,
      {
        'pieces': [
          for (final MapEntry(:key, :value) in times.entries) {'key': key, 'seconds': value},
        ],
      },
    ),
    ('GET', ['recordings', final page, _]) => (
      200,
      {
        'pieces': [
          for (final MapEntry(:key, :value) in (recordings[page] ?? const {}).entries)
            {'key': key, 'data': value['data']},
        ],
        'pictures': [
          for (final piece in (recordings[page] ?? const {}).values)
            for (final name in piece['pictures']! as List<Object?>)
              if (files[name] case final file?)
                {'name': name, 'url': 'http://pretend/files/$name', 'size': file.length},
        ],
        'more': false,
      },
    ),
    _ => throw UnsupportedError('${options.method} $path'),
  };

  /// Names of pictures it won't keep.
  final Set<String> refused = {};

  Json _page(String key) {
    final (revision, paper, things) = pages[key]!;
    return {
      'key': key,
      'revision': revision,
      'paper': paper,
      'things': [...things.values],
    };
  }

  Json _told(String name, int revision, Json? data) => {
    'kind': name.split(' ').first,
    'key': name.split(' ').last,
    'revision': revision,
    'removed': data == null,
    'data': data ?? <String, Object?>{},
  };

  Json _news(int after) => {
    'changes': [
      for (final MapEntry(:key, value: (at, data)) in kept.entries)
        if (at > after) _told(key, at, data),
    ]..sort((a, b) => (a['revision']! as int).compareTo(b['revision']! as int)),
    'revision': revision,
    'more': false,
  };

  Json _keep(Json change) {
    final name = '${change['kind']} ${change['key']}';
    final now = kept[name];
    final removed = change['removed'] == true;
    if (now != null && now.$1 != change['base'] && !(removed && now.$2 == null)) {
      return {..._told(name, now.$1, now.$2), 'saved': false};
    }
    if (removed && now?.$2 == null) return {..._told(name, now?.$1 ?? 0, null), 'saved': true};
    if (change['kind'] == 'page') _tear('${change['key']}');
    if (change['kind'] == 'book' && removed) {
      for (final page in [...now!.$2!['pages']! as List<Object?>, 'front_${change['key']}']) {
        _tear('$page');
      }
    }
    if (change['kind'] != 'page') {
      kept[name] = (++revision, removed ? null : change['data']! as Json);
    }
    return {..._told(name, kept[name]?.$1 ?? 0, kept[name]?.$2), 'saved': true};
  }

  void _tear(String page) {
    if (pages.remove(page) == null) return;
    kept['page $page'] = (++revision, null);
    for (final MapEntry(:key, value: (_, data)) in kept.entries) {
      if (key.startsWith('book ')) (data?['pages'] as List<Object?>?)?.remove(page);
    }
  }

  Json _write(String key, Json body) {
    pageWrites.add(body);
    final now = kept['page $key'];
    final had = pages[key]?.$3 ?? const <String, Json>{};
    final fresh = {
      for (final one in (body['things']! as List<Object?>).cast<Json>()) '${one['id']}': one,
    };
    Json told({required bool saved, List<String> missing = const []}) => {
      'key': key,
      'revision': kept['page $key']?.$1 ?? 0,
      'removed': kept.containsKey('page $key') && kept['page $key']!.$2 == null,
      'saved': saved,
      'missing': missing,
    };
    if ((now?.$1 ?? 0) != body['base'] || (now != null && now.$2 == null)) {
      return told(saved: false);
    }
    final order = (body['order']! as List<Object?>).cast<String>();
    final missing = [
      for (final id in order)
        if (!had.containsKey(id) && !fresh.containsKey(id)) id,
    ];
    if (missing.isNotEmpty) return told(saved: false, missing: missing);
    kept['page $key'] = (++revision, {});
    pages[key] = (
      revision,
      body['paper']! as Json,
      {for (final id in order) id: fresh[id] ?? had[id]!},
    );
    return told(saved: true);
  }
}
