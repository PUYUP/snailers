import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [body] with every picture of the web there: a small square.
Future<void> withPictures(Future<void> Function() body) async {
  final client = _Client();
  debugNetworkImageHttpClientProvider = () => client;
  try {
    await body();
  } finally {
    debugNetworkImageHttpClientProvider = null;
    imageCache
      ..clear()
      ..clearLiveImages();
  }
}

/// Waits for what comes from a file or the phone, however busy the computer is: until [found]
/// is there.
Future<void> waitFor(WidgetTester tester, Finder found) async {
  for (var tries = 0; tries < 250 && found.evaluate().isEmpty; tries++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// A PNG of one point.
final onePoint = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _Client extends Fake implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Request();
}

class _Request extends Fake implements HttpClientRequest {
  @override
  Future<HttpClientResponse> close() async => _Response();
}

class _Response extends Fake implements HttpClientResponse {
  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => onePoint.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.value(onePoint)
          .listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
}
