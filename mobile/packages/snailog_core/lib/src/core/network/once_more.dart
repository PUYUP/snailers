import 'dart:convert';

import 'package:dio/dio.dart';

import '../uuid.dart';
import 'api_errors.dart' show mayPass;

/// Sends again when a connection was cut off, as it is all day on a phone that moves from
/// Wi-Fi to mobile data, or while the server is being renewed. Quick, so a phone that is
/// really offline says so soon.
///
/// Something that's added may have arrived all the same, with only the answer lost. So it goes
/// with a name of its own; sent again under that name, also when somebody taps the button once
/// more, the server does it only once.
class OnceMore extends Interceptor {
  OnceMore(this._dio, {this.waits = const [_soon, _later], this.now = DateTime.now});

  static const _soon = Duration(milliseconds: 300);
  static const _later = Duration(milliseconds: 900);
  static const _key = 'again', _left = 'left';

  /// The header with the name.
  static const name = 'Idempotency-Key';

  /// Who taps again after this means another one.
  static const _sameThing = Duration(minutes: 2);

  final Dio _dio;

  /// Whether what was asked never left the phone, in none of the tries: it didn't even find the
  /// server. Where that isn't certain it may have arrived.
  static bool neverLeft(DioException error) =>
      _isLost(error) && error.requestOptions.extra[_left] != true;

  static bool _isLost(DioException error) =>
      error.type == DioExceptionType.connectionError &&
      '${error.error}'.contains('Failed host lookup');

  /// Before each new try.
  final List<Duration> waits;
  final DateTime Function() now;

  /// What nobody answered: its name, and when that was.
  final _unanswered = <String, (String, DateTime)>{};

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.method == 'POST' && !options.headers.containsKey(name)) {
      _unanswered.removeWhere((_, lost) => now().difference(lost.$2) > _sameThing);
      options.headers[name] = _unanswered[_what(options)]?.$1 ?? newUuid();
    }
    handler.next(options);
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    if (_unanswered.isNotEmpty) _unanswered.remove(_what(response.requestOptions));
    handler.next(response);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final request = err.requestOptions;
    final tries = request.extra[_key] as int? ?? 0;
    if (!_isLost(err)) request.extra[_left] = true;
    // Gone already the first time.
    if (request.method == 'DELETE' && tries > 0 && err.response?.statusCode == 404) {
      return handler.resolve(Response<dynamic>(requestOptions: request, statusCode: 204));
    }
    // One that took too long would only take as long again.
    final slow = switch (err.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.sendTimeout => true,
      _ => false,
    };
    // A page of the digital journal (PUT) has a way of its own.
    if (request.method == 'PUT' || slow || tries >= waits.length || !mayPass(err)) {
      if (request.headers[name] case final String sent when mayPass(err)) {
        if (_what(request) case final what?) _unanswered[what] = (sent, now());
      }
      return handler.next(err);
    }
    await Future<void>.delayed(waits[tries]);
    try {
      request.extra[_key] = tries + 1;
      handler.resolve(await _dio.fetch<dynamic>(request));
    } on DioException catch (again) {
      handler.next(again);
    }
  }

  /// The same for the same thing.
  static String? _what(RequestOptions request) {
    try {
      return '${request.method} ${request.path} ${jsonEncode(request.data)}';
    } on Object {
      return null;
    }
  }
}
