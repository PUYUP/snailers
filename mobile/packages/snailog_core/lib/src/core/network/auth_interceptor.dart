import 'package:dio/dio.dart';

import '../storage/token_storage.dart';

/// Exchanges a refresh token for a new pair.
///
/// Returns `null` only when the server definitively rejects the refresh token;
/// throws on transport errors (being offline must not log the user out).
typedef TokenRefresher = Future<AuthTokens?> Function(String refreshToken);

/// Attaches `Authorization: Bearer <access>` and transparently refreshes on 401.
///
/// [QueuedInterceptor] serialises handlers, so N concurrent requests that all hit
/// an expired token trigger exactly one refresh; the others are retried with the
/// token the first one obtained.
class AuthInterceptor extends QueuedInterceptor {
  AuthInterceptor({
    required this._storage,
    required this._refresh,
    required this._retryClient,
    required this._onSessionExpired,
  });

  static const _retriedKey = 'auth.retried';

  final TokenStorage _storage;
  final TokenRefresher _refresh;

  /// Must NOT include this interceptor, otherwise a retried 401 would wait on the
  /// error queue this handler is holding (deadlock).
  final Dio _retryClient;
  final void Function() _onSessionExpired;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    final tokens = await _storage.read();
    if (tokens != null) {
      options.headers['Authorization'] = 'Bearer ${tokens.access}';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final request = err.requestOptions;
    if (err.response?.statusCode != 401 || request.extra[_retriedKey] == true) {
      return handler.next(err);
    }
    final current = await _storage.read();
    if (current == null) return handler.next(err);

    try {
      var tokens = current;
      // Another queued request may already have refreshed while this one waited.
      if (request.headers['Authorization'] == 'Bearer ${current.access}') {
        final refreshed = await _refresh(current.refresh);
        if (refreshed == null) {
          await _storage.clear();
          _onSessionExpired();
          return handler.next(err);
        }
        await _storage.write(refreshed);
        tokens = refreshed;
      }
      request
        ..headers['Authorization'] = 'Bearer ${tokens.access}'
        ..extra[_retriedKey] = true;
      handler.resolve(await _retryClient.fetch<dynamic>(request));
    } on DioException catch (e) {
      handler.next(e);
    } on Object {
      // An answer that made no sense. Without a word here the request would wait for ever.
      handler.next(err);
    }
  }
}
