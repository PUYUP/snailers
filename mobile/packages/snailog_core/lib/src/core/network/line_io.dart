import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Everything goes along the same connections, to our own server as well as to the storage. A
/// new one is two thirds of the wait for an answer, and dio leaves it after three seconds
/// without a word: about each time somebody taps something.
final HttpClientAdapter sharedLine = IOHttpClientAdapter(
  createHttpClient: () => HttpClient()..idleTimeout = const Duration(minutes: 1),
);
