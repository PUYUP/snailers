import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_api/auth.dart' as auth;

import '../../config/app_config.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/kept/kept_collection.dart';
import '../../features/kept/kept_transport.dart';
import '../../i18n/tr.dart';
import '../storage/token_storage.dart';
import 'auth_interceptor.dart';
import 'line.dart';
import 'once_more.dart';
import '../../features/modules/hobbies.dart';

final tokenStorageProvider = Provider<TokenStorage>((ref) => TokenStorage());

/// Riverpod reads a provider that failed again and again on its own, up to ten times, and
/// says "loading" all that time: for something that's gone, or a phone that's offline, that
/// is most of a minute of a spinner in place of what was on the page. A connection that's
/// just shaky is up to [OnceMore]; a page that can't be shown asks again by itself
/// (`CouldNotLoad`).
Duration? neverByItself(int tries, Object error) => null;

Dio createDio() {
  final dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.apiBaseUrl,
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.receiveTimeout,
    ),
  )..httpClientAdapter = sharedLine;
  // The server's own words, and its emails, in the language of the app.
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        options.headers['Accept-Language'] = appLanguage.code;
        handler.next(options);
      },
    ),
  );
  if (kDebugMode) {
    dio.interceptors.add(LogInterceptor(responseBody: true, logPrint: (o) => debugPrint('$o')));
  }
  return dio;
}

/// Unauthenticated transport for allauth flows (login, signup, refresh, ...).
final authDioProvider = Provider<Dio>((ref) => createDio());

/// Generated django-allauth headless client (`openapi/auth.yaml`).
final authApiProvider = Provider<auth.AuthApi>((ref) => auth.AuthApi(ref.watch(authDioProvider)));

/// Who is signed in, with tokens that work.
final freshTokensProvider = Provider<FreshTokens>((ref) {
  final authApi = ref.watch(authApiProvider);
  return FreshTokens(
    storage: ref.watch(tokenStorageProvider),
    refresh: (refreshToken) => refreshTokens(authApi, refreshToken),
    onSessionExpired: () => ref.read(authControllerProvider.notifier).sessionExpired(),
  );
});

/// Authenticated transport for the domain API: bearer token + silent refresh.
final apiDioProvider = Provider<Dio>((ref) {
  final dio = createDio();
  // Which hobby's app this is: the server scopes the inbox and push devices by it.
  dio.options.headers['X-Snailog-App'] = ref.watch(hobbyProvider).module.toJson();
  return dio
    ..interceptors.insert(
      0,
      AuthInterceptor(tokens: ref.watch(freshTokensProvider), retryClient: createDio()),
    )
    ..interceptors.add(OnceMore(dio));
});

/// Generated domain API client, pinned to REST API v1 (`openapi/api.v1.yaml`).
///
/// An app build targets exactly one API version. Moving to v2 = change this provider
/// to `SnailogApiV2` and fix the compile errors; nothing else in the app depends on it.
///
/// On a phone what it says is remembered, and what's told to it can wait for a connection.
final snailogApiProvider = Provider<SnailogApiV1>((ref) {
  final server = ref.watch(apiDioProvider);
  return SnailogApiV1(
    ref.watch(openKeptProvider) == null
        ? server
        : LaterTransport(server, ref.watch(keptProvider.notifier)),
  );
});

Future<AuthTokens?> refreshTokens(auth.AuthApi api, String refreshToken) async {
  final result = await api.tokens.postTokensRefresh(
    body: auth.PostTokensRefreshRequest(refreshToken: auth.RefreshToken(refreshToken)),
  );
  return switch (result) {
    auth.PostTokensRefresh200(:final value) => AuthTokens(
      access: value.data.accessToken.value,
      // Rotation is on server-side; fall back to the old one if it is ever disabled.
      refresh: value.data.refreshToken?.value ?? refreshToken,
    ),
    auth.PostTokensRefresh400() => null,
  };
}
