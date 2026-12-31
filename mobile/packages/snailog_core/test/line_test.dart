import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/core/json.dart';
import 'package:snailog_core/src/core/network/line.dart';

void main() {
  test('whoever asks goes along the same connection, also after some seconds', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final ports = <int>[];
    server.listen((request) async {
      ports.add(request.connectionInfo!.remotePort);
      request.response.write('{}');
      await request.response.close();
    });
    Dio one() =>
        Dio(BaseOptions(baseUrl: 'http://127.0.0.1:${server.port}'))
          ..httpClientAdapter = sharedLine;

    await one().get<dynamic>('/feed');
    await one().get<dynamic>('/home');
    // dio would have left it after three.
    await Future<void>.delayed(const Duration(milliseconds: 3600));
    await one().get<dynamic>('/feed');
    expect(ports, hasLength(3));
    expect(ports.toSet(), hasLength(1));
  });

  test('a copy is nobody else’s', () {
    final first = {
      'name': 'Kucing 🐈',
      'tags': ['a', 'b'],
      'parts': [
        {'n': 1, 'x': 1.5, 'gone': null, 'on': true},
      ],
    };
    final copy = copyOfJson(first)! as Map<String, Object?>;
    expect(copy, first);
    ((copy['parts']! as List).first as Map)['n'] = 2;
    (copy['tags']! as List).add('c');
    expect((first['parts']! as List).first, containsPair('n', 1));
    expect(first['tags'], hasLength(2));
    expect(jsonOf(utf8.encode(jsonEncode(first))), first);
  });
}
