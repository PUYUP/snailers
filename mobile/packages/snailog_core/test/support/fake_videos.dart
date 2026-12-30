import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:snailog_api/api_v1.dart' show SnailogApiV1;
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/video/cloud/video_cloud.dart';
import 'package:snailog_core/src/features/video/video_piece.dart';
import 'package:snailog_core/src/features/video/video_store.dart';

/// Nobody is signed in, and it's known right away.
class NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

/// A phone on which nothing was recorded, without files.
class NoVideos extends VideoStore {
  NoVideos() : super(() async => throw UnimplementedError());

  @override
  Future<List<VideoPiece>> load() async => [];
  @override
  Future<String?> noted({String of = 'going'}) async => null;
  @override
  Future<void> note(String? text, {String of = 'going'}) async {}
}

/// [now], whatever happens.
class StillVideoCloud extends VideoCloud {
  StillVideoCloud([this.now = const VideoCloudNow()]);

  final VideoCloudNow now;
  final takenOut = <String>[];

  @override
  VideoCloudNow build() => now;
  @override
  Future<void> go() async {}
  @override
  Future<void> takeOut(VideoTake take) async => takenOut.add(take.id);
}

/// The server, as far as it's about videos in the cloud.
class VideoServer implements HttpClientAdapter {
  final files = <String, Uint8List>{};
  final cloud = <String, Map<String, Object?>>{};
  bool offline = false;
  bool plan = true;
  int mostMs = 100 * 3600000;

  /// Ids that are never taken, whatever is sent.
  final never = <String>{};

  /// How many pieces were asked for in one go, and what happens while a file is on its way.
  int page = 200;
  Future<void> Function(String id)? onTheWay;
  final brought = <String>[];
  final _sizes = <String, (String, int, int)>{};

  late final Dio net = Dio(BaseOptions(baseUrl: 'http://x'))..httpClientAdapter = this;
  late final api = SnailogApiV1(net);

  int get _used => cloud.values.fold(0, (sum, one) => sum + (one['ms']! as int));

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
      final id = path.split('whole-').last;
      await onTheWay?.call(id);
      if (options.method != 'GET') {
        files[path] = bytes.takeBytes();
        brought.add(id);
        return say(null);
      }
      return files[path] == null ? say(null, 404) : ResponseBody.fromBytes(files[path]!, 200);
    }
    Map<String, Object?> sent() => (jsonDecode(utf8.decode(bytes.takeBytes())) as Map).cast();
    const all = '/api/v1/video/cloud/';
    switch ((options.method, path)) {
      case ('GET', all):
        final after = int.parse(options.uri.queryParameters['after'] ?? '0');
        final there = cloud.values.skip(after).take(page).toList();
        return say({
          'used_ms': _used,
          'most_ms': mostMs,
          'pieces': there,
          'next': after + page < cloud.length ? '${after + page}' : null,
        });
      case ('POST', all):
        final asked = sent();
        final id = asked['id']! as String;
        if (cloud.containsKey(id)) return say({'url': null, 'token': null}, 201);
        if (!plan) return say({'code': 'sound_plan_needed'}, 402);
        if (never.contains(id)) return say(null, 400);
        if (_used + (asked['ms']! as int) > mostMs) return say({'code': 'cloud_full'}, 409);
        final token = 'whole-$id';
        _sizes[token] = (id, asked['size']! as int, asked['ms']! as int);
        return say({'url': 'http://x/files/$token', 'token': token}, 201);
      case ('POST', '${all}claim/'):
        final asked = sent();
        final token = asked['token']! as String;
        if (!files.containsKey('/files/$token')) return say(null, 400);
        final (id, size, ms) = _sizes[token]!;
        cloud[id] = {...asked..remove('token'), 'id': id, 'size': size, 'ms': ms};
        return say(null, 204);
      case (final method, _) when path.startsWith(all):
        final take = path.split('/').where((part) => part.isNotEmpty).last;
        if (method == 'DELETE') {
          cloud.removeWhere((_, one) => one['take'] == take);
          return say(null, 204);
        }
        return say({
          'pieces': [
            for (final one in cloud.values)
              if (one['take'] == take) {...one, 'url': 'http://x/files/whole-${one['id']}'},
          ],
        });
    }
    return say(null, 404);
  }

  @override
  void close({bool force = false}) {}
}
