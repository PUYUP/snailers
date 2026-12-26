import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../config/app_config.dart';

/// Runs the app so that we hear about errors nobody caught: what went wrong, the phone and
/// the version. Never who it happened to, what they typed, or a picture of the screen.
Future<void> reportingErrors(FutureOr<void> Function() start) async {
  if (AppConfig.sentryDsn.isEmpty || !kReleaseMode) return start();
  await SentryFlutter.init((options) {
    options
      ..dsn = AppConfig.sentryDsn
      ..environment = AppConfig.isProduction ? 'production' : AppConfig.environment
      ..sendDefaultPii = false
      ..enableAutoSessionTracking = false
      ..enableUserInteractionBreadcrumbs = false
      ..enablePrintBreadcrumbs = false
      ..beforeSend = (event, hint) => worthReporting(event.throwable) ? event : null;
  }, appRunner: start);
}

/// Not that a phone is offline: that's no fault of the app, and it happens all day.
@visibleForTesting
bool worthReporting(Object? error) => !(error is DioException && error.response == null);
