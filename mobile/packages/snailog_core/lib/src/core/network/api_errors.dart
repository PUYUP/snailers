import 'package:dio/dio.dart';

import '../../features/auth/application/auth_controller.dart';
import '../../features/live/application/live_outbox.dart' show StillWaiting;
import 'photo_upload.dart' show UnreadablePhoto;
import '../../i18n/tr.dart';

/// A user-facing message for a failed API call.
///
/// DRF validation errors arrive as `{"field": ["message", ...]}` or `["message"]`
/// (or `{"detail": "..."}`); their messages are already written for people.
String describeApiError(Object error) {
  if (error is StillWaiting || error is UnreadablePhoto) return '$error';
  if (error is! DioException) return tr('Something went wrong.');
  final data = error.response?.data;
  final messages = _messages(data).where((m) => m.isNotEmpty).toList();
  if (messages.isNotEmpty && error.response?.statusCode == 400) return messages.join('\n');
  if (error.response?.statusCode == 404) return tr('This item no longer exists.');
  return describeNetworkError(error);
}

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
