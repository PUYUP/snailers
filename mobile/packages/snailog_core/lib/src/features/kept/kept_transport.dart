import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/network/once_more.dart';
import '../../core/uuid.dart';
import 'answers.dart';
import 'errand_rules.dart';
import 'kept_collection.dart';
import 'kept_rules.dart';

/// The way to the server for what's about the collection. The generated client goes by it, and
/// doesn't notice who answers.
class KeptTransport implements Dio {
  KeptTransport(this._server, this._kept);

  final Dio _server;
  final KeptCollection _kept;

  @override
  Future<Response<T>> request<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Options? options,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async {
    Future<Response<T>> ask([Object? body, Options? how]) => _server.request<T>(
      path,
      data: body ?? data,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: how ?? options,
    );
    final method = options?.method ?? 'GET';
    if (method == 'GET' && KeptRules.canRead(path)) {
      return await _kept.read(path, queryParameters ?? const {}, ask) as Response<T>;
    }
    // A photo comes with its picture: `KeptCollection.addPhoto`.
    if (path.endsWith('/photos/') || !KeptRules.canWrite(method, path)) {
      if (method != 'GET') await _kept.told();
      return ask();
    }
    final name = options?.headers?[OnceMore.name] as String?;
    return await _kept.write(
      method,
      path,
      data is String ? jsonDecode(data) as Json : const {},
      (body, called) => ask(
        data == null ? null : jsonEncode(body),
        method != 'POST' || called == null ? options : _named(options, called),
      ),
      name: name,
    ) as Response<T>;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('The collection is only asked with `request`.');
}

Options _named(Options? options, String name) =>
    (options ?? Options()).copyWith(headers: {...?options?.headers, OnceMore.name: name});

/// The request behind something that can be told later ([KeptCollection.errand]), as the
/// generated client makes it.
class Asking {
  Asking(this._mustWait);

  final bool Function(String path, Json body) _mustWait;

  /// What the server is told, and under which name.
  ({String method, String path, Json body, String name})? told;

  /// It went out to the server: who knows whether it got there.
  bool wentOut = false;

  Object? answer;

  static Asking? get _current => Zone.current[Asking] as Asking?;

  Future<T> during<T>(Future<T> Function() tell) => runZoned(tell, zoneValues: {Asking: this});
}

/// The way to the server for everything else. What it says is remembered, to show again when it
/// can't be reached; and what can be told later doesn't wait here for a connection.
class LaterTransport implements Dio {
  LaterTransport(this._server, this._kept);

  final Dio _server;
  final KeptCollection _kept;

  @override
  Future<Response<T>> request<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Options? options,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async {
    Future<Response<T>> ask([Options? how]) => _server.request<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: how ?? options,
      onSendProgress: onSendProgress,
      onReceiveProgress: onReceiveProgress,
    );
    final method = options?.method ?? 'GET', asking = Asking._current;
    if (method == 'GET' && Answers.keeps(path)) {
      return await _kept.asked(path, queryParameters ?? const {}, ask) as Response<T>;
    }
    if (asking == null || !ErrandRules.fits(method, path)) return ask();
    final body = data is String ? jsonDecode(data) as Json : const <String, Object?>{};
    final name = newUuid();
    asking.told = (method: method, path: path, body: body, name: name);
    if (asking._mustWait(path, body)) {
      throw DioException.connectionError(
        requestOptions: RequestOptions(path: path, method: method),
        reason: 'It waits for its turn.',
      );
    }
    asking.wentOut = true;
    final answer = await KeptCollection.patiently(
      ask(method == 'POST' ? _named(options, name) : null),
    );
    asking.answer = answer.data;
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('The server is only asked with `request`.');
}
