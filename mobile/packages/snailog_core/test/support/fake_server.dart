import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart';

/// A server for the collection alone. It goes by the same rules as the real one, which
/// `kept_rules_test.dart` makes sure of. With what can go wrong on the way to it.
class FakeServer implements HttpClientAdapter {
  FakeServer() {
    dio = Dio(BaseOptions(baseUrl: 'https://server'))
      ..httpClientAdapter = this
      // A large answer would be read by another isolate, which a widget test never hears from.
      ..transformer = SyncTransformer();
  }

  late final Dio dio;
  final rules = KeptRules();

  /// Nobody gets through.
  bool unreachable = false;

  /// What's asked arrives, and the answer doesn't.
  bool losesAnswers = false;

  /// One bar of signal: nothing goes wrong, and nothing comes either until this is over.
  Future<void>? wait;

  /// What it says to a request instead of doing it.
  (int, Object?)? Function(String method, String path, Json body)? says;

  /// What was asked behind the question mark, of the request [says] has to answer.
  Map<String, Object?> query = const {};

  /// Every request that arrived, as "POST items/".
  final asked = <String>[];
  final bodies = <Json>[];

  void forgetAsked() {
    asked.clear();
    bodies.clear();
  }

  /// Under which names something was done, and what the answer was.
  final _once = <String, Said>{};

  /// At most this many of each in a part of the copy.
  int atOnce = 100;

  Json item(String id) => rules.item(id)!;

  static DioException noConnection([RequestOptions? options]) => DioException.connectionError(
    requestOptions: options ?? RequestOptions(),
    reason: 'unreachable',
    error: 'SocketException: Failed host lookup: ‘server’',
  );

  /// Does something from elsewhere: another phone, or before the test.
  Said does(String method, String path, [Json body = const {}]) =>
      _do(method, '/api/v1/collection/$path', body);

  Said _do(String method, String path, Json body) {
    final said = rules.write(
      method,
      path,
      KeptRules.withIds(method, path, body),
      now: DateTime.now().toUtc(),
    );
    if (said.status != 201 || !path.endsWith('/photos/')) return said;
    // It has the picture under an address of its own.
    final item = rules.item(path.split('/')[5])!;
    final photo = (item['photos']! as List).last as Json;
    photo['image'] = 'https://server/${photo['id']}#its${photo['id']}';
    photo['thumbnail'] = 'https://server/${photo['id']}#its${photo['id']}_thumb';
    item['cover_photo'] = ((item['photos']! as List).first as Json)['thumbnail'];
    return Said(201, photo);
  }

  Json _copy(String? after) {
    final [kind, place] = (after ?? 'items.0').split('.');
    final from = int.parse(place);
    List<Json> some(Iterable<Json> rows) => rows.skip(from).take(atOnce).toList();
    Json part({List<Json>? items, List<Json>? usages, List<Json>? events, required String next}) =>
        {
          'items': items ?? <Json>[],
          'usages': usages ?? <Json>[],
          'events': events ?? <Json>[],
          'next': next,
          'more': !next.startsWith('since') || kind != 'since',
        };
    final all = rules.events.length;
    if (kind == 'items') {
      final rows = some(rules.items);
      return part(items: rows, next: rows.length < atOnce ? 'usages.0' : 'items.${from + atOnce}');
    }
    if (kind == 'usages') {
      final rows = some(rules.usages);
      return part(
        usages: rows,
        next: rows.length < atOnce ? 'events.0' : 'usages.${from + atOnce}',
      );
    }
    if (kind == 'events') {
      final rows = some(rules.events);
      return part(
        events: rows,
        next: rows.length < atOnce ? 'since.$all' : 'events.${from + atOnce}',
      );
    }
    final events = rules.events.sublist(from);
    final (items, usages) = (<String>{}, <String>{});
    for (final event in events) {
      items.add('${event['item']}');
      if ((event['payload']! as Json)['usage'] case final String usage) usages.add(usage);
    }
    return part(
      items: [for (final id in items) rules.item(id)!],
      usages: [for (final id in usages) rules.usage(id)!],
      events: events,
      next: 'since.$all',
    );
  }

  Future<Said> _answer(RequestOptions options) async {
    final body = options.data is String
        ? jsonDecode(options.data as String) as Json
        : <String, Object?>{};
    final path = options.path;
    asked.add('${options.method} ${path.replaceFirst('/api/v1/collection/', '')}');
    bodies.add(body);
    query = options.queryParameters;
    if (says?.call(options.method, path, body) case (final status, final what)?) {
      return Said(status, what);
    }
    if (path.endsWith('/copy/')) {
      return Said(200, _copy(options.queryParameters['after'] as String?));
    }
    if (options.method == 'GET' && path.endsWith('/photos/')) {
      final ids = '${options.queryParameters['ids']}'.split(',').toSet();
      return Said(200, [
        for (final item in rules.items)
          for (final photo in (item['photos']! as List).cast<Json>())
            if (ids.contains(photo['id'])) photo,
      ]);
    }
    if (options.method == 'GET') {
      return rules.read(
        path,
        options.queryParameters,
        now: DateTime.now().toUtc(),
        happened: (_) async => const [],
      );
    }
    final name = options.headers['Idempotency-Key'] as String?;
    if (_once[name] case final before?) return before;
    final said = _do(options.method, path, body);
    if (name != null && said.worked) _once[name] = said;
    return said;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (unreachable) throw noConnection(options);
    if (wait case final wait?) await wait;
    final said = await _answer(options);
    if (losesAnswers) {
      throw DioException.connectionError(requestOptions: options, reason: 'the answer got lost');
    }
    return ResponseBody.fromString(
      said.body == null ? '' : jsonEncode(said.body),
      said.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
