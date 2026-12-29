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

void main() {
  late _FakeServer server;
  late _MemoryTokenStorage storage;
  late int refreshCalls;
  late bool expired;

  Dio buildClient({required AuthTokens? Function() onRefresh}) {
    Dio withServer() => Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = server;
    return withServer()
      ..interceptors.add(
        AuthInterceptor(
          storage: storage,
          retryClient: withServer(),
          refresh: (_) async {
            refreshCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return onRefresh();
          },
          onSessionExpired: () => expired = true,
        ),
      );
  }

  setUp(() {
    server = _FakeServer();
    storage = _MemoryTokenStorage(const AuthTokens(access: 'stale', refresh: 'r1'));
    refreshCalls = 0;
    expired = false;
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
}
