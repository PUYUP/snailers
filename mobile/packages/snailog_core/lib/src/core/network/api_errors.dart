import 'package:dio/dio.dart';

import '../../features/auth/application/auth_controller.dart';
import '../../features/kept/kept_store.dart' show NotKept;
import '../../features/live/application/live_outbox.dart' show StillWaiting;
import 'photo_upload.dart' show UnreadablePhoto;
import '../../i18n/tr.dart';

/// A user-facing message for a failed API call.
///
/// DRF validation errors arrive as `{"field": ["message", ...]}` or `["message"]`
/// (or `{"detail": "..."}`); their messages are already written for people.
String describeApiError(Object error) {
  if (error is StillWaiting || error is UnreadablePhoto || error is NotKept) return '$error';
  if (error is! DioException) return tr('Something went wrong.');
  final data = error.response?.data;
  final messages = _messages(data).where((m) => m.isNotEmpty).toList();
  if (messages.isNotEmpty && _saidWell.contains(error.response?.statusCode)) {
    return messages.join('\n');
  }
  if (error.response?.statusCode == 404) return tr('This item no longer exists.');
  return describeNetworkError(error);
}

/// What was filled in, or what isn't allowed: only the server knows what about it.
const _saidWell = {400, 403};

/// Whether what was asked for isn't there, or not any more.
bool isGone(Object error) => error is DioException && error.response?.statusCode == 404;

/// Whether the same request may well work a moment later: no connection, or a server that
/// is just being renewed.
bool mayPass(Object error) =>
    error is DioException &&
    switch (error.response?.statusCode) {
      null => error.type != DioExceptionType.cancel,
      502 || 503 || 504 => true,
      _ => false,
    };

Iterable<String> _messages(Object? data) sync* {
  switch (data) {
    case String():
      yield data;
    case List():
      for (final entry in data) {
        yield* _messages(entry);
      }
    case Map():
      for (final value in data.values) {
        yield* _messages(value);
      }
  }
}
