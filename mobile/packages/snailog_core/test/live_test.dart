import 'dart:async';

import 'package:camera/camera.dart' show CameraDescription;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/item_detail_page.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/presentation/live_maker.dart' show camerasProvider;
import 'package:snailog_core/src/config/app_config.dart';
import 'package:snailog_core/src/features/live/application/live_socket.dart';
import 'package:snailog_core/src/features/live/presentation/live_session_page.dart';
import 'package:snailog_core/src/features/live/presentation/live_timeline.dart';
import 'package:snailog_core/src/features/live/presentation/live_tab.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/skeleton.dart';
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
  'watching': 3,
  'mine': mine,
  'cover': null,
  'materials_used': timeline.where((e) => e['kind'] == 'material').length,
  'timeline': timeline,
};

Map<String, Object?> materialEntry({String? name, int? quantity = 1, int minutesAgo = 0}) => {
  'id': 'm-${name ?? 'private'}',
  'kind': 'material',
  'at': DateTime.now().subtract(Duration(minutes: minutesAgo)).toIso8601String(),
  'note': '',
  'image': null,
  'thumbnail': null,
  'aspect_ratio': null,
  'material_name': name,
  'material_kind': 'consumable',
  'part_name': null,
  'quantity': quantity,
};

Map<String, Object?> noteEntry(String note, {int minutesAgo = 0}) => {
  'id': 'n-$note',
  'kind': 'update',
  'at': DateTime.now().subtract(Duration(minutes: minutesAgo)).toIso8601String(),
  'note': note,
  'image': null,
  'thumbnail': null,
  'aspect_ratio': null,
  'material_name': null,
  'material_kind': null,
  'part_name': null,
  'quantity': null,
};

/// No saved sign-in: the live socket stays closed in tests.
class _NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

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

Future<void> pump(
  WidgetTester tester,
  MockLiveClient api,
  Widget home, {
  MockCollectionClient? collection,
}) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(
        path: '/live/sessions/:id',
        builder: (_, state) => Text(
          [
            'session ${state.pathParameters['id']}',
            ?state.uri.queryParameters['moment'],
          ].join(' at '),
        ),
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
        collectionApiProvider.overrideWithValue(collection ?? emptyCollection()),
        tokenStorageProvider.overrideWithValue(_NoTokens()),
        camerasProvider.overrideWithValue(() async => <CameraDescription>[]),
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
    registerFallbackValue(const UsageCreateRequest(creation: '', material: ''));
    registerFallbackValue(const UsageReverseRequest());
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

  testWidgets('watchers see one moment at a time, named only when shared', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          timeline: [
            materialEntry(name: 'Gold washi', quantity: 2, minutesAgo: 6),
            materialEntry(minutesAgo: 3),
            noteEntry('Next: lettering the date'),
          ],
        ),
      ),
    );
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();
    expect(find.textContaining('LIVE'), findsOneWidget);
    expect(find.bySemanticsLabel('3 watching'), findsOneWidget);
    expect(find.text('Next: lettering the date'), findsOneWidget); // the newest
    expect(find.text('3 moments'), findsOneWidget);
    expect(find.text('Now: gluing washi'), findsOneWidget);
    expect(find.text('Finish'), findsNothing); // not mine

    await tester.tap(find.byTooltip('Earlier moment'));
    await tester.pumpAndSettle();
    expect(find.text('A private material'), findsOneWidget);
    expect(find.text('Back to live · 1 newer'), findsOneWidget);

    await tester.tap(find.byTooltip('Earlier moment'));
    await tester.pumpAndSettle();
    expect(find.text('2 × Gold washi'), findsOneWidget);
    await tester.tap(find.text('Back to live · 2 newer'));
    await tester.pumpAndSettle();
    expect(find.text('Next: lettering the date'), findsOneWidget);
    expect(find.textContaining('Back to live'), findsNothing);
  });

  testWidgets("the maker's stage posts a note", (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    when(
      () => api.liveUpdatesCreate(
        id: sessionId,
        note: any(named: 'note'),
        image: any(named: 'image'),
      ),
    ).thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();
    expect(find.text('The camera isn’t available here.'), findsOneWidget); // no camera in tests
    // The mode buttons line up with Home; the camera's box starts to their right.
    final home = tester.getRect(find.byTooltip('Home'));
    final modes = tester.getRect(find.byTooltip('Camera'));
    expect(modes.left, home.left);
    expect(tester.getRect(find.text('Choose a photo')).left, greaterThan(modes.right));
    expect(modes.size, home.size); // the same size as Home
    final viewfinder = tester.getSize(
      find.ancestor(of: find.text('Choose a photo'), matching: find.byType(ClipRRect)).first,
    );
    // As wide as the materials card (after the buttons, 12 from the edge), 3:4 where it fits.
    expect(
      viewfinder.width,
      tester.view.physicalSize.width / tester.view.devicePixelRatio - 72 - 12,
    );
    expect(viewfinder.height, lessThanOrEqualTo(viewfinder.width * 4 / 3 + 0.5));
    // What's under the stage moves up to meet the viewfinder: no empty band between.
    final frame = tester.getRect(
      find.ancestor(of: find.text('Choose a photo'), matching: find.byType(ClipRRect)).first,
    );
    final bar = tester.getRect(find.text('Nothing added yet'));
    expect(bar.top - frame.bottom, lessThan(48));
    // The timeline takes the rest of the screen: nothing left empty at the bottom.
    final timeline = tester.getRect(
      find.ancestor(of: find.text('Timeline'), matching: find.byType(Card)).first,
    );
    final screen = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(screen - timeline.bottom, lessThan(20));
    expect(timeline.height, greaterThan(120));
    expect(find.text('Your status · shown to everyone watching'), findsOneWidget);

    final barOnCamera = tester.getTopLeft(find.text('Nothing added yet')).dy;
    await tester.tap(find.byTooltip('Text'));
    await tester.pumpAndSettle();
    // Every mode has the camera's stage height: what's below doesn't move.
    expect(tester.getTopLeft(find.text('Nothing added yet')).dy, barOnCamera);
    final field = tester.widget<EditableText>(
      find.descendant(of: find.byKey(const Key('live-note')), matching: find.byType(EditableText)),
    );
    expect(field.focusNode.hasFocus, isTrue); // ready to type
    await tester.enterText(find.byKey(const Key('live-note')), 'Base layer done');
    await tester.tap(find.text('Post note'));
    await tester.pumpAndSettle();
    verify(() => api.liveUpdatesCreate(id: sessionId, note: 'Base layer done', image: null))
        .called(1);
  });

  testWidgets('the maker uses a material in one tap and undoes it from the bar', (tester) async {
    final api = fakeLive();
    var used = false;
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          mine: true,
          timeline: [if (used) materialEntry(name: 'Gold washi', quantity: 1)],
        ),
      ),
    );
    final collection = emptyCollection(
      items: [
        itemJson(name: 'Gold washi', parts: [partJson(quantity: 4)]),
      ],
    );
    when(() => collection.collectionUsagesCreate(body: any(named: 'body'))).thenAnswer((_) async {
      used = true;
      return Usage.fromJson({
        'id': 'm-Gold washi',
        'creation': {'id': creationId, 'name': 'Tuesday page', 'kind': 'creation'},
        'material': {
          'id': '01900000-0000-7000-8000-000000000001',
          'name': 'Gold washi',
          'kind': 'consumable',
        },
        'part_id': '01900000-0000-7000-8000-0000000000a1',
        'part_name': '',
        'quantity': 1,
        'lots': <Object>[],
        'note': '',
        'occurred_at': '2026-11-19T20:00:00Z',
        'recorded_at': '2026-11-19T20:00:00Z',
        'reversed_at': null,
        'reversal_note': null,
      });
    });
    when(
      () => collection.collectionUsagesReverseCreate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((invocation) async {
      used = false;
      return Usage.fromJson({
        'id': 'm-Gold washi',
        'creation': {'id': creationId, 'name': 'Tuesday page', 'kind': 'creation'},
        'material': {
          'id': '01900000-0000-7000-8000-000000000001',
          'name': 'Gold washi',
          'kind': 'consumable',
        },
        'part_id': null,
        'part_name': null,
        'quantity': 1,
        'lots': <Object>[],
        'note': '',
        'occurred_at': '2026-11-19T20:00:00Z',
        'recorded_at': '2026-11-19T20:00:00Z',
        'reversed_at': '2026-11-19T20:05:00Z',
        'reversal_note': '',
      });
    });
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), collection: collection);
    await tester.pumpAndSettle();
    expect(find.text('Nothing added yet'), findsOneWidget);
    await tester.tap(find.byTooltip('Material'));
    await tester.pumpAndSettle();
    expect(find.text('4 left'), findsOneWidget);

    // Hundreds of pens: the list is searched on the server.
    await tester.enterText(find.byKey(const Key('material-search')), 'gold');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    verify(
      () => collection.collectionItemsList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        module: any(named: 'module'),
        kind: any(named: 'kind'),
        inventory: true,
        status: any(named: 'status'),
        retired: any(named: 'retired'),
        archived: any(named: 'archived'),
        draft: any(named: 'draft'),
        tag: any(named: 'tag'),
        q: 'gold',
      ),
    ).called(1);

    await tester.tap(find.text('Use 1'));
    await tester.pumpAndSettle();
    final sent =
        verify(() => collection.collectionUsagesCreate(body: captureAny(named: 'body')))
                .captured
                .single
            as UsageCreateRequest;
    expect((sent.creation, sent.quantity), (creationId, 1));
    expect(find.text('Gold washi × 1'), findsWidgets); // the bar (and the stage list)
    expect(find.byType(SnackBar), findsNothing); // nothing covers the timeline

    await tester.tap(find.widgetWithText(TextButton, 'Undo'));
    await tester.pumpAndSettle();
    verify(
      () => collection.collectionUsagesReverseCreate(
        id: 'm-Gold washi',
        body: any(named: 'body'),
      ),
    ).called(1);
    expect(find.text('Nothing added yet'), findsOneWidget);
  });

  testWidgets('materials show a skeleton until they load', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    final collection = emptyCollection();
    final loading = Completer<PaginatedItemList>();
    when(
      () => collection.collectionItemsList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        module: any(named: 'module'),
        kind: any(named: 'kind'),
        inventory: true,
        status: any(named: 'status'),
        retired: any(named: 'retired'),
        archived: any(named: 'archived'),
        draft: any(named: 'draft'),
        tag: any(named: 'tag'),
        q: any(named: 'q'),
      ),
    ).thenAnswer((_) => loading.future);
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), collection: collection);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Material'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel('Loading your materials'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final row = tester.getSize(find.byType(SkeletonBox).first);
    expect(row, const Size(40, 40));

    loading.complete(
      PaginatedItemList.fromJson({
        'next': null,
        'previous': null,
        'results': [
          itemJson(name: 'Gold washi', parts: [partJson(quantity: 4)]),
        ],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SkeletonBox), findsNothing);
    expect(find.text('4 left'), findsOneWidget);
  });

  testWidgets('the maker reviews every note and removes one', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          mine: true,
          timeline: [noteEntry('Base layer done', minutesAgo: 5), noteEntry('Glue drying')],
        ),
      ),
    );
    when(
      () => api.liveUpdatesDestroy(
        id: sessionId,
        updateId: any(named: 'updateId'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();
    expect(find.text('“Glue drying”'), findsOneWidget); // the last thing added

    // On the camera, the list opens on photos; on text, on notes.
    await tester.tap(find.byTooltip('Everything in this session'));
    await tester.pumpAndSettle();
    expect(find.text('No photos yet.'), findsOneWidget);
    Navigator.of(tester.element(find.text('This session'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Text'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Everything in this session'));
    await tester.pumpAndSettle();
    expect(find.text('No photos yet.'), findsNothing);
    expect(find.text('Base layer done'), findsWidgets);
    await tester.tap(find.widgetWithText(TextButton, 'Remove').last);
    await tester.pumpAndSettle();
    verify(() => api.liveUpdatesDestroy(id: sessionId, updateId: 'n-Base layer done')).called(1);
  });

  testWidgets('the maker finishes and lands on the published creation', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    when(() => api.liveFinishCreate(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true, live: false)));
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish & publish'));
    await tester.pumpAndSettle();

    verify(() => api.liveFinishCreate(id: sessionId)).called(1);
    expect(find.text('item $creationId'), findsOneWidget);
  });

  test('the socket address follows the API, with the token', () {
    final uri = liveSocketUri(sessionId, 'abc');
    expect(uri.scheme, AppConfig.apiBaseUrl.startsWith('https') ? 'wss' : 'ws');
    expect(uri.path, '/ws/live/$sessionId/');
    expect(uri.queryParameters['token'], 'abc');
  });

  testWidgets('a creation made live keeps its photos and notes', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          mine: true,
          live: false,
          timeline: [
            noteEntry('base layer', minutesAgo: 30),
            materialEntry(name: 'Gold washi', minutesAgo: 20),
            noteEntry('all done', minutesAgo: 10),
          ],
        ),
      ),
    );
    final collection = emptyCollection();
    when(() => collection.collectionItemsRetrieve(id: creationId)).thenAnswer(
      (_) async => ItemDetail.fromJson(
        detailJson(
          itemJson(id: creationId, kind: 'creation', name: 'Tuesday page'),
          liveSessionId: sessionId,
        ),
      ),
    );
    const none = PaginatedUsageList(next: null, previous: null, results: []);
    when(
      () => collection.collectionItemsMaterialsList(
        id: creationId,
        pageSize: any(named: 'pageSize'),
      ),
    ).thenAnswer((_) async => none);
    when(
      () => collection.collectionItemsUsedInList(
        id: creationId,
        pageSize: any(named: 'pageSize'),
      ),
    ).thenAnswer((_) async => none);
    await pump(tester, api, const ItemDetailPage(itemId: creationId), collection: collection);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('all done'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Made live'), findsOneWidget);
    expect(find.text('base layer'), findsOneWidget);
    expect(find.text('Gold washi'), findsNothing); // listed with the materials instead
    await tester.tap(find.text('base layer'));
    await tester.pumpAndSettle();
    expect(find.text('session $sessionId at n-base layer'), findsOneWidget);
  });

  testWidgets('a session opens at the moment asked for', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          live: false,
          timeline: [
            materialEntry(name: 'Gold washi', minutesAgo: 6),
            materialEntry(name: 'Red pen', minutesAgo: 3),
          ],
        ),
      ),
    );
    final first = materialEntry(name: 'Gold washi')['id']! as String;
    await pump(tester, api, LiveSessionPage(sessionId: sessionId, momentId: first));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 2'), findsOneWidget);
  });

  testWidgets('tapping a moment on the timeline picks it', (tester) async {
    final start = DateTime.now().subtract(const Duration(minutes: 10));
    int? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SizedBox(
            height: 84,
            child: LiveTimeline(
              start: start,
              entries: [
                TimelineEntry.fromJson(noteEntry('first', minutesAgo: 8)),
                TimelineEntry.fromJson(noteEntry('second', minutesAgo: 2)),
              ],
              selected: 1,
              onSelect: (index) => picked = index,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final notes = find.bySemanticsLabel(RegExp(r'^Note at'));
    expect(notes, findsNWidgets(2));
    await tester.tap(notes.first);
    expect(picked, 0);
  });

  testWidgets('swiping the timeline steps moment by moment, the picked one on top', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          live: false,
          timeline: [
            for (final name in ['a', 'b', 'c', 'd', 'e']) materialEntry(name: name, minutesAgo: 5),
          ],
        ),
      ),
    );
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();
    final ruler = find.byType(LiveTimeline);
    // Markers paint in order: the last one is on top.
    Finder top() => find.descendant(of: ruler, matching: find.byType(InkResponse)).last;
    void onStage(int position) {
      expect(find.textContaining('$position of 5'), findsOneWidget);
      final icon = tester.widget<Icon>(find.descendant(of: top(), matching: find.byType(Icon)));
      expect(icon.color, AppTheme.light().colorScheme.onPrimary);
    }

    onStage(5);
    await tester.fling(ruler, const Offset(30, 0), 800); // a short swipe: one back
    await tester.pumpAndSettle();
    onStage(4);
    final drag = await tester.startGesture(tester.getCenter(ruler));
    await drag.moveBy(const Offset(20, 0)); // takes hold
    for (var i = 0; i < 5; i++) {
      await drag.moveBy(const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await drag.up();
    await tester.pumpAndSettle();
    onStage(2); // 100 px: two steps, and passing pages don't change that
    await tester.drag(ruler, const Offset(-600, 0)); // past the end stops at the last
    await tester.pumpAndSettle();
    onStage(5);
  });

  testWidgets('an ended session: notes clear of the arrows, no "Now"', (tester) async {
    final api = fakeLive();
    final long = 'A note that goes on and on. ' * 17;
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          live: false,
          timeline: [
            noteEntry('first', minutesAgo: 9),
            noteEntry(long, minutesAgo: 6),
            noteEntry('last', minutesAgo: 3),
          ],
        ),
      ),
    );
    await pump(tester, api, LiveSessionPage(sessionId: sessionId, momentId: 'n-$long'));
    await tester.pumpAndSettle();
    final note = tester.getRect(
      find.ancestor(of: find.text(long), matching: find.byType(SingleChildScrollView)),
    );
    expect(note.left, greaterThan(tester.getRect(find.byTooltip('Earlier moment')).right));
    expect(note.right, lessThan(tester.getRect(find.byTooltip('Later moment')).left));
    expect(note.bottom, lessThan(tester.getRect(find.textContaining('2 of 3')).top));
    expect(find.textContaining('Now:'), findsNothing);
  });

  testWidgets('clock times stay inside the timeline', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 380,
            height: 84,
            child: LiveTimeline(start: DateTime.now(), entries: const [], selected: null),
          ),
        ),
      ),
    );
    expect(
      find.descendant(of: find.byType(LiveTimeline), matching: find.byType(ClipRect)),
      findsOneWidget,
    );
  });
}
