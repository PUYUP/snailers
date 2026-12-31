import 'package:dio/dio.dart';

/// A browser sees to its connections itself.
final HttpClientAdapter sharedLine = HttpClientAdapter();
