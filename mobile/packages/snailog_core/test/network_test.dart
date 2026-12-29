import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/core/network/once_more.dart';
import 'package:snailog_core/src/core/paged.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';

/// Rows by the number they have on the server, newest first.
class _Rows extends PagedController<int> {
  static List<int> server = [];
  static final List<(String?, int)> asked = [];
  static Object? broken;
  static Future<void>? wait;

  @override
  int get pageSize => 20;

  @override
  Object? idOf(int row) => row;

  @override
  Future<(List<int>, String?)> fetchPage(String? cursor, int size) async {
    asked.add((cursor, size));
    final (from, now) = (offsetOf(cursor), [...server]);
    await wait;
    if (broken case final error?) throw error;
    return partOf(now.skip(from).take(size).toList(), cursor, size);
  }
}

final _rows = AsyncNotifierProvider.autoDispose<_Rows, Paged<int>>(_Rows.new);

/// Answers from a list, one after the other: a status, or no connection for null.
class _Shaky implements HttpClientAdapter {
  _Shaky(this.answers);

  final List<int?> answers;
  final List<RequestOptions> seen = [];
  final List<Object?> names = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? _, Future<void>? _) async {
    seen.add(options);
    names.add(options.headers['Idempotency-Key']);
    final status = answers.length > 1 ? answers.removeAt(0) : answers.single;
    if (status == null) {
      throw DioException.connectionError(requestOptions: options, reason: 'cut off');
    }
    return ResponseBody.fromString(
      jsonEncode({'status': status}),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Keystore extends Mock implements FlutterSecureStorage {}

void main() {
  group('a list read page by page', () {
    late ProviderContainer app;
    setUp(() {
      _Rows.server = [for (var n = 200; n > 0; n--) n];
      _Rows.asked.clear();
      _Rows.broken = null;
      _Rows.wait = null;
      app = ProviderContainer(retry: (_, _) => null);
      addTearDown(app.dispose);
      app.listen(_rows, (_, _) {}, fireImmediately: true);
    });

    _Rows list() => app.read(_rows.notifier);
    Paged<int> page() => app.read(_rows).requireValue;

    test('more comes on asking, until there is none', () async {
      await app.read(_rows.future);
      expect((page().items.length, page().hasMore), (20, true));
      await list().loadMore();
      expect(page().items, _Rows.server.take(40));
      expect(await list().loadAll(), isTrue);
      expect(page().items, _Rows.server);
      expect(page().hasMore, isFalse);
      _Rows.asked.clear();
      await list().loadMore();
      expect(_Rows.asked, isEmpty);
    });

    test('a page that doesn’t come leaves what was there, and can be asked for again', () async {
      await app.read(_rows.future);
      _Rows.broken = 'offline';
      await list().loadMore();
      expect((page().items.length, page().failed, page().goesOn), (20, true, false));
      expect(await list().loadAll(), isFalse);
      // Pulled down: that's told, and the rows stay.
      await expectLater(list().startOver(), throwsA('offline'));
      expect(page().items, hasLength(20));
      _Rows.broken = null;
      await list().loadMore();
      expect((page().items.length, page().failed), (40, false));
    });

    test('something new on top doesn’t bring rows twice', () async {
      await app.read(_rows.future);
      _Rows.server.insertAll(0, [203, 202, 201]);
      await list().loadMore();
      expect(page().items.toSet(), hasLength(page().items.length));
      expect(page().items.last, 164);
    });

    test('read anew after a change it is as long as it was', () async {
      await app.read(_rows.future);
      for (var n = 0; n < 4; n++) {
        await list().loadMore();
      }
      expect(page().items, hasLength(100));
      _Rows.server.remove(150);
      _Rows.asked.clear();
      app.invalidate(_rows);
      await app.read(_rows.future);
      expect(page().items, hasLength(100));
      expect(page().items, isNot(contains(150)));
      expect(_Rows.asked, [(null, 100)]); // in one go
      await list().startOver();
      expect(page().items, hasLength(20));
    });

    test('a page of the list before isn’t added to the one read anew', () async {
      await app.read(_rows.future);
      final slow = Future<void>.delayed(const Duration(milliseconds: 40));
      _Rows.wait = slow;
      final late = list().loadMore();
      _Rows.wait = null;
      _Rows.server = [for (var n = 60; n > 0; n--) n];
      app.invalidate(_rows);
      await app.read(_rows.future);
      await late;
      expect(page().items, _Rows.server.take(20));
    });

    test('left while it is loading', () async {
      await app.read(_rows.future);
      _Rows.wait = Future<void>.delayed(const Duration(milliseconds: 20));
      final going = list().loadMore();
      app.dispose();
      await going;
    });
  });

  group('sent again when the connection was cut off', () {
    var now = DateTime(2026, 12, 29, 12);
    (Dio, _Shaky) client(List<int?> answers) {
      final server = _Shaky(answers);
      final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = server;
      dio.interceptors.add(
        OnceMore(dio, waits: const [Duration.zero, Duration.zero], now: () => now),
      );
      return (dio, server);
    }

    test('it arrives in the end, under one name', () async {
      final (dio, server) = client([null, 503, 201]);
      final answer = await dio.post<dynamic>('/items', data: {'name': 'Washi'});
      expect(answer.statusCode, 201);
      expect(server.seen, hasLength(3));
      expect(server.names.toSet(), hasLength(1));
      expect(server.names.first, isNotNull);
      // The next one like it is another one.
      await dio.post<dynamic>('/items', data: {'name': 'Washi'});
      expect(server.names.toSet(), hasLength(2));
    });

    test('tapped again after it failed it is still the same one, for a while', () async {
      final (dio, server) = client([null]);
      Future<void> tap(String name) => expectLater(
        dio.post<dynamic>('/items', data: {'name': name}),
        throwsA(isA<DioException>()),
      );
      await tap('Washi');
      await tap('Washi');
      expect(server.seen, hasLength(6));
      expect(server.names.toSet(), hasLength(1));
      await tap('Pen');
      expect(server.names.toSet(), hasLength(2));
      now = now.add(const Duration(minutes: 3));
      await tap('Washi');
      expect(server.names.toSet(), hasLength(3));
    });

    test('what the server says is taken at its word', () async {
      final (dio, server) = client([400]);
      await expectLater(dio.post<dynamic>('/items'), throwsA(isA<DioException>()));
      expect(server.seen, hasLength(1));
    });

    test('gone at the second try means it was gone at the first', () async {
      final (dio, server) = client([null, 404]);
      expect((await dio.delete<dynamic>('/items/1')).statusCode, 204);
      expect(server.seen, hasLength(2));
      // At the first try it's really not there.
      final (other, _) = client([404]);
      await expectLater(other.delete<dynamic>('/items/1'), throwsA(isA<DioException>()));
    });

    test('a page of the journal has a way of its own', () async {
      final (dio, server) = client([null]);
      await expectLater(dio.put<dynamic>('/pages/1'), throwsA(isA<DioException>()));
      expect(server.seen, hasLength(1));
    });
  });

  group('the way in is kept', () {
    late _Keystore keystore;
    late List<String> deleted;
    setUp(() {
      keystore = _Keystore();
      deleted = [];
      when(() => keystore.delete(key: any(named: 'key')))
          .thenAnswer((call) async => deleted.add(call.namedArguments[#key] as String));
      when(
        () => keystore.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenThrow(PlatformException(code: 'full'));
    });

    void reading(Future<String?> Function() answer) =>
        when(() => keystore.read(key: any(named: 'key'))).thenAnswer((_) => answer());

    test('a keystore that is busy for a moment doesn’t sign anyone out', () async {
      var tries = 0;
      reading(() async => tries++ < 1 ? throw PlatformException(code: 'busy') : 'token');
      expect((await TokenStorage(keystore).read())?.access, 'token');
      expect(deleted, isEmpty);
    });

    test('a phone that’s still locked: they’re there once it isn’t', () async {
      var locked = true;
      reading(
        () async => locked
            ? throw PlatformException(code: 'Unexpected security result code', details: -25308)
            : 'token',
      );
      final tokens = TokenStorage(keystore);
      expect(await tokens.read(), isNull);
      expect(deleted, isEmpty);
      locked = false;
      expect((await tokens.read())?.refresh, 'token');
    });

    test('what nobody can read any more is thrown away, once', () async {
      var tries = 0;
      reading(() async {
        tries++;
        throw PlatformException(code: 'BadPaddingException');
      });
      final tokens = TokenStorage(keystore);
      expect(await tokens.read(), isNull);
      expect(deleted, hasLength(2));
      final before = tries;
      expect(await tokens.read(), isNull);
      expect(tries, before);
      // Signed in for as long as the app runs, also when it can't be written down.
      await tokens.write(const AuthTokens(access: 'a', refresh: 'r'));
      expect((await tokens.read())?.access, 'a');
    });
  });
}
