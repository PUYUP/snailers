import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/core/network/auth_interceptor.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';

class _MemoryTokenStorage implements TokenStorage {
  _MemoryTokenStorage(this._tokens);
  AuthTokens? _tokens;

  @override
  Future<AuthTokens?> read() async => _tokens;
  @override
  Future<void> write(AuthTokens tokens) async => _tokens = tokens;
  @override
  Future<void> clear() async => _tokens = null;
}

/// Accepts only `Bearer <validToken>`, otherwise answers 401.
class _FakeServer implements HttpClientAdapter {
  String validToken = 'fresh';
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? _, Future<void>? _) async {
    calls++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final ok = options.headers['Authorization'] == 'Bearer $validToken';
    return ResponseBody.fromString(
      jsonEncode(ok ? {'ok': true} : {'detail': 'expired'}),
      ok ? 200 : 401,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// One like the server's, good for five minutes from [since].
String _jwt(DateTime since) {
  String part(Object value) => base64Url.encode(utf8.encode(jsonEncode(value)));
  final from = since.millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'none'})}.${part({'sub': '7', 'iat': from, 'exp': from + 300})}.x';
}

void main() {
  late _FakeServer server;
  late _MemoryTokenStorage storage;
  late int refreshCalls;
  late bool expired;
  late DateTime now;

  Dio buildClient({required AuthTokens? Function() onRefresh}) {
    Dio withServer() => Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = server;
    return withServer()
      ..interceptors.add(
        AuthInterceptor(
          retryClient: withServer(),
          tokens: FreshTokens(
            storage: storage,
            now: () => now,
            refresh: (_) async {
              refreshCalls++;
              await Future<void>.delayed(const Duration(milliseconds: 10));
              return onRefresh();
            },
            onSessionExpired: () => expired = true,
          ),
        ),
      );
  }

  setUp(() {
    server = _FakeServer();
    storage = _MemoryTokenStorage(const AuthTokens(access: 'stale', refresh: 'r1'));
    refreshCalls = 0;
    expired = false;
    now = DateTime.utc(2027, 1, 1, 12);
  });

  test('concurrent 401s trigger exactly one refresh, then all requests succeed', () async {
    final dio = buildClient(
      onRefresh: () => const AuthTokens(access: 'fresh', refresh: 'r2'),
    );

    final responses = await Future.wait(List.generate(5, (_) => dio.get<dynamic>('/api/v1/x')));

    expect(responses.map((r) => r.statusCode), everyElement(200));
    expect(refreshCalls, 1);
    expect((await storage.read())?.refresh, 'r2');
    expect(expired, isFalse);
  });

  test('rejected refresh token clears the session and signals expiry', () async {
    final dio = buildClient(onRefresh: () => null);

    await expectLater(
      dio.get<dynamic>('/api/v1/x'),
      throwsA(isA<DioException>().having((e) => e.response?.statusCode, 'status', 401)),
    );
    expect(await storage.read(), isNull);
    expect(expired, isTrue);
  });

  test('a connection that goes before the new tokens are here signs nobody out', () async {
    final gone = DioException.connectionError(requestOptions: RequestOptions(), reason: 'gone');
    final dio = buildClient(onRefresh: () => throw gone);

    // It says that there's no connection, not that somebody isn't signed in.
    await expectLater(
      dio.get<dynamic>('/api/v1/x'),
      throwsA(
        isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.connectionError)
            .having((e) => e.response, 'response', isNull),
      ),
    );
    expect((await storage.read())?.refresh, 'r1');
    expect(expired, isFalse);
  });

  test('a still-failing retry is not retried again (no refresh loop)', () async {
    server.validToken = 'never';
    final dio = buildClient(
      onRefresh: () => const AuthTokens(access: 'fresh', refresh: 'r2'),
    );

    await expectLater(dio.get<dynamic>('/api/v1/x'), throwsA(isA<DioException>()));
    expect(refreshCalls, 1);
    expect(server.calls, 2);
  });

  test('tokens that are over are renewed before anything is sent, once for all', () async {
    storage = _MemoryTokenStorage(
      AuthTokens(access: _jwt(now.subtract(const Duration(hours: 3))), refresh: 'r1'),
    );
    server.validToken = _jwt(now);
    final dio = buildClient(
      onRefresh: () => AuthTokens(access: _jwt(now), refresh: 'r2'),
    );

    await Future.wait(List.generate(5, (_) => dio.get<dynamic>('/api/v1/x')));
    expect(refreshCalls, 1);
    expect(server.calls, 5, reason: 'none was turned away');

    now = now.add(const Duration(minutes: 4));
    await dio.get<dynamic>('/api/v1/x');
    expect(refreshCalls, 1, reason: 'still good');
    now = now.add(const Duration(seconds: 50));
    server.validToken = _jwt(now);
    await dio.get<dynamic>('/api/v1/x');
    expect((refreshCalls, server.calls), (2, 7));
  });

  test('a clock that is an hour ahead costs one renewal, not one each time', () async {
    final byTheServer = now.subtract(const Duration(hours: 1));
    storage = _MemoryTokenStorage(AuthTokens(access: _jwt(byTheServer), refresh: 'r1'));
    server.validToken = _jwt(byTheServer);
    final dio = buildClient(
      onRefresh: () => AuthTokens(access: _jwt(byTheServer), refresh: 'r2'),
    );

    for (var i = 0; i < 4; i++) {
      await dio.get<dynamic>('/api/v1/x');
    }
    expect((refreshCalls, server.calls), (1, 4));
  });

  test('who signs out while new tokens are fetched stays signed out', () async {
    final dio = buildClient(
      onRefresh: () {
        storage._tokens = null;
        return const AuthTokens(access: 'fresh', refresh: 'r2');
      },
    );

    await expectLater(dio.get<dynamic>('/api/v1/x'), throwsA(isA<DioException>()));
    expect(await storage.read(), isNull);
    expect(expired, isFalse);
  });

  test('without a connection it says so at once, also when the tokens are over', () async {
    storage = _MemoryTokenStorage(
      AuthTokens(access: _jwt(now.subtract(const Duration(days: 1))), refresh: 'r1'),
    );
    final gone = DioException.connectionError(requestOptions: RequestOptions(), reason: 'gone');
    final dio = buildClient(onRefresh: () => throw gone);

    await expectLater(
      dio.get<dynamic>('/api/v1/x'),
      throwsA(
        isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.connectionError)
            .having((e) => e.requestOptions.path, 'path', '/api/v1/x'),
      ),
    );
    expect(server.calls, 0);
    expect((await storage.read())?.refresh, 'r1');
  });
}
