import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/presentation/live_session_page.dart';
import 'package:snailog_core/src/features/live/presentation/live_tab.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_api/api_v1.dart';

import 'support/fake_collection.dart';

class MockLiveClient extends Mock implements LiveClient {}

const sessionId = '01900000-0000-7000-8000-0000000000d9';
const creationId = '01900000-0000-7000-8000-0000000000c9';

Map<String, Object?> sessionJson({
  bool mine = false,
  bool live = true,
  String status = 'gluing washi',
  List<Map<String, Object?>> timeline = const [],
}) => {
  'id': sessionId,
  'author': {'handle': 'budi', 'name': 'Budi', 'avatar': null},
  'creation_id': creationId,
  'module': 'journaling',
  'name': 'Tuesday page',
  'sensitive': false,
  'status': status,
  'started_at': DateTime.now().subtract(const Duration(minutes: 23)).toIso8601String(),
  'ended_at': live ? null : DateTime.now().toIso8601String(),
  'finished': !live,
  'is_live': live,
  'mine': mine,
  'cover': null,
  'materials_used': timeline.where((e) => e['kind'] == 'material').length,
  'timeline': timeline,
};

Map<String, Object?> materialEntry({String? name, int? quantity = 1}) => {
  'id': 'm-${name ?? 'private'}',
  'kind': 'material',
  'at': DateTime.now().toIso8601String(),
  'note': '',
  'image': null,
  'thumbnail': null,
  'aspect_ratio': null,
  'material_name': name,
  'material_kind': 'consumable',
  'part_name': null,
  'quantity': quantity,
};

MockLiveClient fakeLive({List<Map<String, Object?>> now = const [], LiveSession? mine}) {
  final api = MockLiveClient();
  when(
    () => api.liveList(
      state: any(named: 'state'),
      module: any(named: 'module'),
    ),
  ).thenAnswer(
    (invocation) async => invocation.namedArguments[#state] == LiveListState.recent
        ? []
        : [for (final json in now) LiveSession.fromJson(json)],
  );
  when(api.liveMineList).thenAnswer((_) async => [?mine]);
  return api;
}

Future<void> pump(WidgetTester tester, MockLiveClient api, Widget home) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(
        path: '/live/sessions/:id',
        builder: (_, state) => Text('session ${state.pathParameters['id']}'),
      ),
      GoRoute(
        path: '/items/:id',
        builder: (_, state) => Text('item ${state.pathParameters['id']}'),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        liveApiProvider.overrideWithValue(api),
        collectionApiProvider.overrideWithValue(emptyCollection()),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() {
    registerFallbackValue(
      const StartRequest(name: '', visibility: VisibilityEnum.public, sensitive: false),
    );
  });

  testWidgets('Live lists who is making something, with their status', (tester) async {
    await pump(tester, fakeLive(now: [sessionJson()]), const LiveTab());
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Tuesday page'), findsOneWidget);
    expect(find.textContaining('@budi'), findsOneWidget);
    expect(find.text('“gluing washi”'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('Start asks what you are making, then opens the session', (tester) async {
    final api = fakeLive();
    when(() => api.liveCreate(body: any(named: 'body')))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    await pump(tester, api, const LiveTab());

    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('live-name')), 'Tuesday page');
    await tester.tap(find.text('Link only'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await tester.pumpAndSettle();

    final body =
        verify(() => api.liveCreate(body: captureAny(named: 'body'))).captured.single
            as StartRequest;
    expect((body.name, body.visibility), ('Tuesday page', VisibilityEnum.unlisted));
    expect(find.text('session $sessionId'), findsOneWidget);
  });

  testWidgets('followers see private materials without their names', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          timeline: [
            materialEntry(name: 'Gold washi', quantity: 2),
            materialEntry(),
          ],
        ),
      ),
    );
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    expect(find.text('Used 2 × Gold washi'), findsOneWidget);
    expect(find.text('Used a private material'), findsOneWidget);
    expect(find.text('Finish & publish'), findsNothing); // not mine
  });

  testWidgets('the maker finishes and lands on the published creation', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    when(() => api.liveFinishCreate(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true, live: false)));
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));

    final finish = find.widgetWithText(FilledButton, 'Finish & publish');
    await tester.scrollUntilVisible(finish, 200);
    await tester.tap(finish);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();

    verify(() => api.liveFinishCreate(id: sessionId)).called(1);
    expect(find.text('item $creationId'), findsOneWidget);
  });
}
