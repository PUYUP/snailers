import 'dart:convert';

import 'package:dio/dio.dart';

import '../storage/token_storage.dart';

/// Exchanges a refresh token for a new pair.
///
/// Returns `null` only when the server definitively rejects the refresh token;
/// throws on transport errors (being offline must not log the user out).
typedef TokenRefresher = Future<AuthTokens?> Function(String refreshToken);

/// What stands in an access token, or null when it can't be read.
Map<String, Object?>? claimsOf(String access) {
  try {
    final claims = utf8.decode(base64Url.decode(base64Url.normalize(access.split('.')[1])));
    return jsonDecode(claims) as Map<String, Object?>;
  } on Object {
    return null;
  }
}

/// The tokens of whoever is signed in. They're good for a few minutes; new ones are fetched
/// before the first request that needs them, instead of after each of them was turned away.
class FreshTokens {
  FreshTokens({
    required this._storage,
    required this._refresh,
    required this._onSessionExpired,
    this._now = DateTime.now,
  });

  /// One that ends on its way there is as good as over.
  static const _justBefore = Duration(seconds: 15);

  final TokenStorage _storage;
  final TokenRefresher _refresh;
  final void Function() _onSessionExpired;
  final DateTime Function() _now;

  /// How far the phone's clock is ahead of the server's, as far as we know by now.
  Duration _ahead = Duration.zero;

  /// However many ask at the same time, the server is asked once.
  Future<AuthTokens?>? _asking;

  /// Null when nobody is signed in. Throws when new ones are needed and there's no connection.
  Future<AuthTokens?> read() async {
    final tokens = await _storage.read();
    return tokens == null || !_isOver(tokens.access) ? tokens : renewed(tokens.access);
  }

  /// In place of the one that was turned away; null when nobody is signed in any more.
  Future<AuthTokens?> renewed(String access) async {
    if (_asking case final asking?) return asking;
    final tokens = await _storage.read();
    // Another request had it renewed while this one was on its way.
    if (tokens == null || tokens.access != access) return tokens;
    return _asking ??= _exchange(tokens).whenComplete(() => _asking = null);
  }

  Future<AuthTokens?> _exchange(AuthTokens old) async {
    final fresh = await _refresh(old.refresh);
    final now = await _storage.read();
    // Signed out, or in as someone else, while the server was asked: that counts.
    if (now?.refresh != old.refresh) return now;
    if (fresh == null) {
      await _storage.clear();
      _onSessionExpired();
      return null;
    }
    if (claimsOf(fresh.access)?['iat'] case final num since) {
      _ahead = _now().difference(_at(since));
    }
    await _storage.write(fresh);
    return fresh;
  }

  bool _isOver(String access) {
    final until = claimsOf(access)?['exp'];
    return until is num && _now().subtract(_ahead).isAfter(_at(until).subtract(_justBefore));
  }

  static DateTime _at(num seconds) => DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round());
}

/// Attaches `Authorization: Bearer <access>`, and tries again with new tokens on a 401: when
/// the phone's clock is wrong, or the server changed its mind.
class AuthInterceptor extends Interceptor {
  AuthInterceptor({required this._tokens, required this._retryClient});

  static const _retriedKey = 'auth.retried';

  final FreshTokens _tokens;

  /// Must NOT include this interceptor: what's turned away twice stays turned away.
  final Dio _retryClient;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    try {
      if (await _tokens.read() case final tokens?) _sign(options, tokens);
      handler.next(options);
    } on DioException catch (error) {
      // No connection for the tokens is none for this either; those after us may try again.
      handler.reject(error.copyWith(requestOptions: options), true);
    } on Object {
      // An answer that made no sense: without them, then.
      handler.next(options);
    }
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final request = err.requestOptions;
    final sent = request.headers['Authorization'];
    if (err.response?.statusCode != 401 || request.extra[_retriedKey] == true || sent is! String) {
      return handler.next(err);
    }
    try {
      final tokens = await _tokens.renewed(sent.substring(_bearer.length));
      if (tokens == null) return handler.next(err);
      _sign(request, tokens);
      request.extra[_retriedKey] = true;
      handler.resolve(await _retryClient.fetch<dynamic>(request));
    } on DioException catch (e) {
      handler.next(e);
    } on Object {
      // An answer that made no sense. Without a word here the request would wait for ever.
      handler.next(err);
    }
  }

  static const _bearer = 'Bearer ';

  static void _sign(RequestOptions request, AuthTokens tokens) =>
      request.headers['Authorization'] = '$_bearer${tokens.access}';
}
