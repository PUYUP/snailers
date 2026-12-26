import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/core/error_reports.dart';

void main() {
  test('a phone without a connection is not an error to report', () {
    final request = RequestOptions(path: '/');
    expect(worthReporting(StateError('ours')), isTrue);
    expect(worthReporting(null), isTrue);
    expect(
      worthReporting(DioException.connectionError(requestOptions: request, reason: '')),
      isFalse,
    );
    final refused = DioException.badResponse(
      statusCode: 500,
      requestOptions: request,
      response: Response<void>(requestOptions: request, statusCode: 500),
    );
    expect(worthReporting(refused), isTrue);
  });
}
