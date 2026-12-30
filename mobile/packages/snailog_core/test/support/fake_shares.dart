import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:snailog_api/api_v1.dart' show SnailogApiV1;

/// The server, as far as it's about what others hear.
class ShareServer implements HttpClientAdapter {
  final files = <String, Uint8List>{};

  /// By what they're about, the last ones last.
  final shares = <String, Map<String, Object?>>{};

  /// What can be seen by others.
  final seen = <String>{};
  final counted = <String>{};
  int? limit = 2;
  bool offline = false;
  int brought = 0;

  /// The answer to `sound/heard/`.
  List<Map<String, Object?>> heard = const [];

  late final Dio net = Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = this;
  late final api = SnailogApiV1(net);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    if (offline) throw const SocketException('offline');
    final bytes = BytesBuilder();
    await body?.forEach(bytes.add);
    final path = options.uri.path;
    ResponseBody say(Object? json, [int status = 200]) => ResponseBody.fromString(
      json == null ? '' : jsonEncode(json),
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );
    if (path.startsWith('/files/')) {
      files[path] = bytes.takeBytes();
      brought++;
      return say(null);
    }
    Map<String, Object?> sent() => (jsonDecode(utf8.decode(bytes.takeBytes())) as Map).cast();
    switch ((options.method, path)) {
      case ('GET', '/api/v1/sound/shares/'):
        final after = int.tryParse(options.uri.queryParameters['after'] ?? '0')!;
        final all = shares.values.toList().reversed.skip(after).toList();
        return say({
          'limit': limit,
          'used': counted.length,
          'renews_at': '2027-01-01T00:00:00Z',
          'counted': limit == null ? const <String>[] : [...counted],
          'shares': all.take(200).toList(),
          'next': all.length > 200 ? after + 200 : null,
        });
      case ('POST', '/api/v1/sound/shares/'):
        final token = 'token${files.length}';
        return say({'url': 'http://x/files/$token', 'token': token}, 201);
      case ('POST', '/api/v1/sound/shares/kept/'):
        final asked = sent();
        final about = asked['about']! as String;
        if (!files.containsKey('/files/${asked['token']}')) return say(null, 400);
        if (!seen.contains(about)) return say({'detail': 'Nothing yet.'}, 404);
        if (!counted.contains(about) && limit != null && counted.length >= limit!) {
          return say({'code': 'sounds_used_up'}, 402);
        }
        counted.add(about);
        return say(put(asked['kind']! as String, about, parts: asked['parts']! as List));
      case ('DELETE', _):
        shares.remove(path.split('/').where((part) => part.isNotEmpty).last);
        return say(null, 204);
      case ('GET', _) when path.startsWith('/api/v1/sound/heard/'):
        return say({'sounds': heard});
    }
    return say(null, 404);
  }

  Map<String, Object?> put(
    String kind,
    String about, {
    List<Object?> parts = const [],
    String title = 'Tuesday page',
  }) => shares[about] = {
    'kind': kind,
    'about': about,
    'heard': 'excerpts',
    'ms': parts.fold<int>(0, (sum, part) => sum + ((part! as Map)['ms'] as int)),
    'creation': 'c-$about',
    'title': title,
    'changed_at': '2026-12-20T09:00:00Z',
  };

  @override
  void close({bool force = false}) {}
}
