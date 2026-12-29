import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog_core/src/features/notifications/application/push_line.dart';
import 'package:snailog_core/src/features/notifications/application/push_service.dart';
import 'package:snailog_core/src/routing/router.dart';

class _Api extends Mock implements NotificationsClient {}

/// A phone whose pushes are pushed by hand.
class _Line implements PushLine {
  final taps = StreamController<PushData>.broadcast();
  final here = StreamController<PushHere>.broadcast();
  final names = StreamController<String>.broadcast();
  PushData? opened;
  String? name = 'token';
  bool works = true;
  int forgotten = 0;

  @override
  Future<void> open() async {
    if (!works) throw Exception('no Google Play here');
  }

  @override
  Future<bool> ask() async => true;
  @override
  Future<bool> mayRing() async => true;
  @override
  Future<String?> token() async => name ?? (throw Exception('SERVICE_NOT_AVAILABLE'));
  @override
  Stream<String> get tokens => names.stream;
  @override
  Future<void> forget() async => forgotten++;
  @override
  Stream<PushHere> get arrived => here.stream;
  @override
  Stream<PushData> get tapped => taps.stream;
  @override
  Future<PushData?> first() async => opened;
}

class _Phone extends Phone {
  final kinds = <NewsKind>[];

  @override
  Future<String> zone() async => 'Asia/Jakarta';
  @override
  Future<void> newsKinds(List<NewsKind> all) async => kinds
    ..clear()
    ..addAll(all);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    registerFallbackValue(const DeviceRequest(token: '', platform: PlatformEnum.android));
    registerFallbackValue(const DeviceTokenRequest(token: ''));
    registerFallbackValue(const MarkReadRequest());
  });

  late _Api api;
  late _Line line;
  late GoRouter router;
  late PushService push;
  late _Phone phone;

  /// What the server was told, and whether that works.
  late List<DeviceRequest> told;
  late bool online;

  setUp(() {
    (api, line, phone, told, online) = (_Api(), _Line(), _Phone(), [], true);
    when(() => api.notificationsDevicesCreate(body: any(named: 'body'))).thenAnswer((asked) async {
      if (!online) throw Exception('no line');
      told.add(asked.namedArguments[#body] as DeviceRequest);
    });
    when(() => api.notificationsDevicesUnregisterCreate(body: any(named: 'body')))
        .thenAnswer((_) async {});
    when(() => api.notificationsReadCreate(body: any(named: 'body'))).thenAnswer((_) async {});
    router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('home')),
        GoRoute(path: '/live/sessions/:id', builder: (_, state) => Text('live ${state.uri}')),
        GoRoute(path: '/stats/book', builder: (_, state) => Text('book ${state.uri}')),
        GoRoute(path: '/feed/items/:id', builder: (_, state) => Text('item ${state.uri}')),
        GoRoute(
          path: '/feed/items/:id/comments/:comment',
          builder: (_, state) => Text('comment ${state.uri}'),
        ),
      ],
    );
    final all = ProviderContainer(
      overrides: [
        notificationsApiProvider.overrideWithValue(api),
        pushLineProvider.overrideWithValue(line),
        routerProvider.overrideWithValue(router),
        phoneProvider.overrideWithValue(phone),
      ],
    );
    addTearDown(all.dispose);
    push = all.read(pushServiceProvider);
  });

  testWidgets('what was tapped opens, also when the server can’t be told', (tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    online = false;
    line.opened = {'type': 'following_went_live', 'live_session_id': 's1', 'notification_id': 'n1'};
    await push.start();
    await tester.pumpAndSettle();
    expect(find.text('live /live/sessions/s1'), findsOneWidget);
    verify(() => api.notificationsReadCreate(body: any(named: 'body'))).called(1);
    expect(told, isEmpty);

    // Looked at again, with a connection.
    online = true;
    await push.start();
    expect(told.single.reminds, isTrue);
    expect(told.single.zone, 'Asia/Jakarta');
    expect(told.single.token, 'token');
    // And not each time.
    await push.start();
    expect(told, hasLength(1));

    line.taps.add({'type': 'month_book', 'month': '2026-11'});
    await tester.pumpAndSettle();
    expect(find.text('book /stats/book?month=2026-11'), findsOneWidget);
  });

  testWidgets('what somebody said opens right there', (tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await push.start();
    for (final type in ['commented', 'replied', 'mentioned', 'comment_liked']) {
      line.taps.add({'type': type, 'item_id': 'i', 'comment_id': type});
      await tester.pumpAndSettle();
      expect(find.text('comment /feed/items/i/comments/$type'), findsOneWidget);
    }
    // A comment of mine that was removed: what it was about, as others see it.
    line.taps.add({'type': 'taken_down', 'item_id': 'i', 'comment_id': 'c'});
    await tester.pumpAndSettle();
    expect(find.text('item /feed/items/i'), findsOneWidget);
  });

  testWidgets('time to write is said while the app is open, and the rest is in the inbox', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await push.start();
    // Each kind has a place of its own to come in at, by the names the server uses.
    expect(
      [for (final kind in phone.kinds) (kind.id, kind.loud)],
      [('moments', true), ('comments', true), ('news', false)],
    );
    line.here.add((data: {'type': 'liked'}, words: 'Budi liked “Page”'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Budi'), findsNothing);
    line.here.add((data: {'type': 'time_to_write'}, words: 'Time to write\nWhat stayed with you?'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('What stayed with you?'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.textContaining('What stayed with you?'), findsNothing);
  });

  test('a phone that gets its name later is told of then', () async {
    line.name = null;
    await push.start();
    expect(told, isEmpty);
    line.names.add('late');
    await pumpEventQueue();
    expect(told.single.token, 'late');
    // Another language.
    await push.speak();
    expect(told, hasLength(2));
  });

  test('without Google Play it’s off, and asked for again', () async {
    line.works = false;
    await push.start();
    await push.stop();
    expect((told.length, line.forgotten), (0, 0));
    line.works = true;
    await push.start();
    expect(told, hasLength(1));
  });

  test('signed out it’s taken back, and the next one here is told of anew', () async {
    await push.start();
    await push.stop();
    verify(() => api.notificationsDevicesUnregisterCreate(body: any(named: 'body'))).called(1);
    expect(line.forgotten, 1);
    await push.stop(over: true); // once is enough
    expect(line.forgotten, 1);

    await push.start();
    expect(told, hasLength(2));
    // The session is over: the server doesn't listen, but nothing gets here any more.
    await push.stop(over: true);
    verifyNever(() => api.notificationsDevicesUnregisterCreate(body: any(named: 'body')));
    expect(line.forgotten, 2);
  });
}
