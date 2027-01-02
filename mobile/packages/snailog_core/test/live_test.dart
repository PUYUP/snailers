import 'dart:async';
import 'dart:io' show Directory, File;

import 'package:camera/camera.dart' show CameraDescription;
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/paper_fields.dart'
    show ChoiceTile;
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/live/presentation/creation_page.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sound_voice.dart' show soundVoiceProvider;
import 'package:snailog_core/src/features/sound/sound_widgets.dart' show ReplayControls, WaveSlider;
import 'package:snailog_core/src/features/sound/sounds.dart' show soundStoreProvider;
import 'package:snailog_core/src/features/video/stage_camera.dart' show camerasProvider;
import 'package:snailog_core/src/features/video/video_controls.dart' show videoIsThereProvider;
import 'package:snailog_core/src/features/live/presentation/moment_video.dart';
import 'package:snailog_core/src/features/video/film.dart' show FilmView;
import 'package:snailog_core/src/features/video/video_piece.dart';
import 'package:snailog_core/src/features/video/video_store.dart';
import 'package:snailog_core/src/config/app_config.dart';
import 'package:snailog_core/src/features/live/application/live_outbox.dart';
import 'package:snailog_core/src/features/live/application/live_socket.dart';
import 'package:snailog_core/src/features/live/application/outbox_files.dart';
import 'package:snailog_core/src/features/live/application/outbox_store.dart';
import 'package:snailog_core/src/features/live/application/speech_input.dart';
import 'package:snailog_core/src/features/live/presentation/live_session_page.dart';
import 'package:snailog_core/src/features/live/presentation/live_stage.dart';
import 'package:snailog_core/src/features/live/presentation/live_timeline.dart';
import 'package:snailog_core/src/features/live/presentation/stage_layout.dart';
import 'package:snailog_core/src/features/live/presentation/live_card.dart';
import 'package:snailog_core/src/features/live/presentation/live_tab.dart';
import 'package:snailog_core/src/features/live/presentation/live_video_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/skeleton.dart';
import 'package:snailog_core/src/ui/stickers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';

// ignore: depend_on_referenced_packages, it comes with video_player
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/fake_sound.dart';
import 'support/fake_video.dart';
import 'support/shots.dart';

class MockLiveClient extends Mock implements LiveClient {}

const sessionId = '01900000-0000-7000-8000-0000000000d9';
const creationId = '01900000-0000-7000-8000-0000000000c9';

Map<String, Object?> sessionJson({
  bool mine = false,
  bool live = true,
  String status = 'gluing washi',
  List<Map<String, Object?>> timeline = const [],
  List<String> photos = const [],
  bool sensitive = false,
}) => {
  'id': sessionId,
  'author': {'handle': 'budi', 'name': 'Budi', 'avatar': null},
  'creation_id': creationId,
  'module': 'journaling',
  'name': 'Tuesday page',
  'sensitive': sensitive,
  'status': status,
  'started_at': DateTime.now().subtract(const Duration(minutes: 23)).toIso8601String(),
  'ended_at': live ? null : DateTime.now().toIso8601String(),
  'finished': !live,
  'is_live': live,
  'pack': '',
  'watching': 3,
  'mine': mine,
  'cover': null,
  'photos': photos,
  'material_photos': <String>[],
  'materials_used': timeline.where((e) => e['kind'] == 'material').length,
  'timeline': timeline,
  'is_following': false,
  'live_bell': false,
  'share_url': null,
  'asking': 0,
  'visibility': 'public',
};

Map<String, Object?> materialEntry({String? name, int? quantity = 1, int minutesAgo = 0}) => {
  'id': 'm-${name ?? 'private'}',
  'kind': 'material',
  'at': DateTime.now().subtract(Duration(minutes: minutesAgo)).toIso8601String(),
  'note': '',
  'image': null,
  'thumbnail': null,
  'aspect_ratio': null,
  'video_ms': null,
  'video_heard': false,
  'video_going': false,
  'video_parts': <int>[],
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
  'video_ms': null,
  'video_heard': false,
  'video_going': false,
  'video_parts': <int>[],
  'material_name': null,
  'material_kind': null,
  'part_name': null,
  'quantity': null,
};

/// A recognizer the test speaks for.
class FakeSpeech implements SpeechInput {
  String? locale;
  late void Function(String words) hear;
  late void Function(String? problem) end;
  int stops = 0;
  int cancels = 0;

  @override
  Future<void> listen({
    required String locale,
    required void Function(String words) onWords,
    required void Function(String? problem) onEnd,
  }) async {
    this.locale = locale;
    hear = onWords;
    end = onEnd;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> cancel() async => cancels++;
}

/// No saved sign-in: the live socket stays closed in tests.
class _NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

When<Future<List<PlannedLive>>> planning(MockLiveClient api) => when(
  () => api.livePlannedList(
    module: any(named: 'module'),
    limit: any(named: 'limit'),
    offset: any(named: 'offset'),
  ),
);

MockLiveClient fakeLive({List<Map<String, Object?>> now = const [], LiveSession? mine}) {
  final api = MockLiveClient();
  when(
    () => api.liveList(
      state: any(named: 'state'),
      module: any(named: 'module'),
      limit: any(named: 'limit'),
      offset: any(named: 'offset'),
    ),
  ).thenAnswer(
    (asked) async => asked.namedArguments[#state] == LiveListState.recent
        ? []
        : askedPart([for (final json in now) LiveSession.fromJson(json)], asked),
  );
  planning(api).thenAnswer((_) async => []);
  when(
    () => api.liveMineList(
      state: any(named: 'state'),
      limit: any(named: 'limit'),
      offset: any(named: 'offset'),
    ),
  ).thenAnswer((_) async => [?mine]);
  return api;
}

Future<MockFeedClient> pump(
  WidgetTester tester,
  MockLiveClient api,
  Widget home, {
  MockCollectionClient? collection,
  SpeechInput? speech,
  SharedPreferences? preferences,
  VideoStore? videos,
  SoundStore? sounds,
}) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final feed = fakeFeed();
  when(() => feed.feedRetrieve(id: any(named: 'id'))).thenAnswer(
    (_) async => FeedItem.fromJson({...feedItemJson(id: creationId), 'live_session_id': sessionId}),
  );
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
        path: '/items/:id/manage',
        builder: (_, state) => Text('manage ${state.pathParameters['id']}'),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        liveApiProvider.overrideWithValue(api),
        feedApiProvider.overrideWithValue(feed),
        collectionApiProvider.overrideWithValue(collection ?? emptyCollection()),
        tokenStorageProvider.overrideWithValue(_NoTokens()),
        camerasProvider.overrideWithValue(() async => <CameraDescription>[]),
        if (speech != null) speechInputProvider.overrideWithValue(speech),
        if (preferences != null) preferencesProvider.overrideWithValue(preferences),
        if (videos != null) ...[
          videoStoreProvider.overrideWith((_) async => videos),
          videoIsThereProvider.overrideWithValue(true),
        ],
        if (sounds != null) ...[
          soundStoreProvider.overrideWith((_) async => sounds),
          soundVoiceProvider.overrideWithValue(FakeVoice.new),
        ],
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return feed;
}

/// A moment of the timeline with only this [note].
Matcher posts(String note) => isA<UpdateRequest>()
    .having((body) => body.note, 'note', note)
    .having((body) => body.photo, 'photo', null);

class _FakeUploader implements PhotoUploader {
  bool connected = false;
  int prepared = 0;

  @override
  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) async {
    prepared++;
    return PreparedPhoto(photo: file, thumbnail: file);
  }

  @override
  Future<String> send(PreparedPhoto photo, {void Function(double)? onProgress}) async {
    if (!connected) {
      throw DioException.connectionError(requestOptions: RequestOptions(), reason: 'offline');
    }
    return 'token-${photo.photo.length}';
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(
      const StartRequest(name: '', visibility: VisibilityEnum.public, sensitive: false),
    );
    registerFallbackValue(PlannedLiveRequest(name: '', startsAt: DateTime(2026)));
    registerFallbackValue(const PatchedChangeRequest());
    registerFallbackValue(const UsageCreateRequest(creation: '', material: ''));
    registerFallbackValue(const UsageReverseRequest());
    registerFallbackValue(const UpdateRequest());
    registerFallbackValue(const FinishRequest());
    registerFallbackValue(const LiveStickerRequest(sticker: StickerEnum.soNeat));
  });

  testWidgets('Live lists who is making something, with their status', (tester) async {
    await pump(tester, fakeLive(now: [sessionJson()]), const LiveTab());
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Tuesday page'), findsOneWidget);
    expect(find.textContaining('@budi'), findsOneWidget);
    expect(find.text('“gluing washi”'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Tuesday page by @budi, live for 23 m, 3 watching, gluing washi'),
      findsOneWidget,
    );
  });

  testWidgets('a card in Live goes through the photos of the session, unless motion is off', (
    tester,
  ) async {
    int? shown() => tester.widget<LiveSlides>(find.byType(LiveSlides)).current;
    final api = fakeLive(
      now: [
        sessionJson(photos: ['https://x.test/1.jpg', 'https://x.test/2.jpg']),
      ],
    );
    await pump(tester, api, const LiveTab());
    expect(shown(), 1); // the latest first
    await tester.pump(const Duration(milliseconds: 2650));
    await tester.pump(const Duration(milliseconds: 2650));
    expect(shown(), 0);
    await tester.pump(const Duration(milliseconds: 2650));
    expect(shown(), 1);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump(const Duration(seconds: 12));
    expect(shown(), 1);
  });

  testWidgets('a sensitive one is blurred in Live, but not for its maker', (tester) async {
    bool blurred() => tester
        .widget<ImageFiltered>(
          find.ancestor(of: find.byType(LiveSlides), matching: find.byType(ImageFiltered)),
        )
        .enabled;
    const photos = ['https://x.test/1.jpg'];
    final json = sessionJson(photos: photos, sensitive: true);
    await pump(tester, fakeLive(now: [json]), const LiveTab());
    expect(blurred(), isTrue);
    expect(find.text('Sensitive'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    final mine = sessionJson(photos: photos, sensitive: true, mine: true);
    await pump(tester, fakeLive(now: [mine]), const LiveTab());
    expect(blurred(), isFalse);
    expect(find.text('Sensitive'), findsNothing);
  });

  testWidgets('the maker changes washi and the rest while live', (tester) async {
    final api = fakeLive();
    final json = sessionJson(mine: true, sensitive: true);
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(json));
    when(
      () => api.livePartialUpdate(
        id: sessionId,
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => LiveSessionDetail.fromJson(json));
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));

    await tester.tap(find.byTooltip('Live settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sensitive content'));
    await tester.tap(find.text('Link only'));
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final body =
        verify(
              () => api.livePartialUpdate(
                id: sessionId,
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as PatchedChangeRequest;
    expect(
      (body.name, body.sensitive, body.visibility, body.pack, body.status),
      ('Tuesday page', false, VisibilityEnum.unlisted, null, null),
    );
    expect(find.text('Live settings'), findsNothing);
  });

  testWidgets('whether everyone, or nobody, can watch from now on is asked', (tester) async {
    Future<void> choose(String who, {required String from}) async {
      final api = fakeLive();
      final json = sessionJson(mine: true)..['visibility'] = from;
      when(() => api.liveRetrieve(id: sessionId))
          .thenAnswer((_) async => LiveSessionDetail.fromJson(json));
      when(
        () => api.livePartialUpdate(
          id: sessionId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => LiveSessionDetail.fromJson(json));
      await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
      await tester.tap(find.byTooltip('Live settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(who));
      await tester.pump();
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      verifyNever(
        () => api.livePartialUpdate(
          id: sessionId,
          body: any(named: 'body'),
        ),
      );
      expect(
        find.text(
          who == 'Public'
              ? 'Your followers are told.'
              : 'Whoever is watching can’t go on watching.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(who == 'Public' ? 'Make it public' : 'Make it private'));
      await tester.pumpAndSettle();
      verify(
        () => api.livePartialUpdate(
          id: sessionId,
          body: any(named: 'body'),
        ),
      ).called(1);
      await tester.pumpWidget(const SizedBox());
    }

    await choose('Public', from: 'private');
    await choose('Private', from: 'public');
  });

  testWidgets('a live is planned for later, and followers can ask for a reminder', (tester) async {
    final starts = DateTime.now().add(const Duration(days: 2));
    PlannedLive planned({bool mine = false, bool reminded = false}) => PlannedLive.fromJson({
      'id': 'p${mine ? 1 : 2}',
      'author': {'handle': 'nala', 'name': 'Nala', 'avatar': null},
      'module': 'journaling',
      'name': mine ? 'My evening' : 'Garden letters',
      'starts_at': starts.toUtc().toIso8601String(),
      'mine': mine,
      'waiting': 8,
      'reminded': reminded,
    });
    final api = fakeLive();
    var reminded = false;
    planning(api).thenAnswer(
      (asked) async => askedPart([planned(reminded: reminded), planned(mine: true)], asked),
    );
    when(() => api.livePlannedCreate(body: any(named: 'body')))
        .thenAnswer((_) async => planned(mine: true));
    when(() => api.livePlannedRemindCreate(id: 'p2')).thenAnswer((_) async {
      reminded = true;
      return planned(reminded: true);
    });
    await pump(tester, api, const LiveTab());

    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('live-name')), 'My evening');
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('day-2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('hour-21')));
    await tester.pumpAndSettle();
    expect(find.textContaining(', 9 PM'), findsOneWidget);
    await tester.ensureVisible(find.text('Plan this live'));
    await tester.tap(find.text('Plan this live'));
    await tester.pumpAndSettle();
    final body =
        verify(() => api.livePlannedCreate(body: captureAny(named: 'body'))).captured.single
            as PlannedLiveRequest;
    final today = DateTime.now();
    expect(body.name, 'My evening');
    expect(body.startsAt.toLocal(), DateTime(today.year, today.month, today.day + 2, 21));

    // It leads to the ones coming up.
    expect(find.text('Nala, 8 waiting'), findsOneWidget);
    expect(find.text('You, 8 waiting'), findsOneWidget);
    expect(find.text('Call off'), findsOneWidget); // mine only
    await tester.tap(find.text('Remind me'));
    await tester.pumpAndSettle();
    expect(find.text('We’ll remind you'), findsOneWidget);
  });

  testWidgets('a maker can be followed while watching, asked after a sticker', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson()));
    when(
      () => api.liveStickersCreate(
        id: sessionId,
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {});
    final feed = await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    when(() => feed.feedAuthorsFollowCreate(handle: 'budi')).thenAnswer(
      (_) async => AuthorProfile.fromJson(const {
        'pages': 0,
        'drawer': 0,
        'made': 0,
        'drawer_tags': <Object>[],
        'favorites': <Object>[],
        'web_url': null,
        'handle': 'budi',
        'name': '',
        'avatar': null,
        'bio': '',
        'creations': 1,
        'follower_count': 1,
        'following_count': 1,
        'is_following': true,
        'live_bell': false,
        'mine': false,
      }),
    );
    expect(find.text('Follow'), findsOneWidget);

    await tester.tap(find.byTooltip('Send a sticker'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(WordSticker).first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Budi got your sticker'), findsOneWidget);
    await tester.tap(find.text('Follow Budi'));
    await tester.pump(const Duration(milliseconds: 300));
    verify(() => feed.feedAuthorsFollowCreate(handle: 'budi')).called(1);
    expect(find.textContaining('Budi got your sticker'), findsNothing);
    expect(find.text('Following'), findsOneWidget);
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

  testWidgets('a live is private, unless everyone was told of it already', (tester) async {
    await loadLetters();
    Future<VisibilityEnum> starts({PlannedLive? planned}) async {
      final api = fakeLive();
      if (planned != null) planning(api).thenAnswer((_) async => [planned]);
      when(() => api.liveCreate(body: any(named: 'body')))
          .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
      await pump(tester, api, LiveTab(coming: planned != null));
      await tester.pumpAndSettle();
      await tester.tap(planned == null ? find.text('Start') : find.text('Start now'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('live-name')), 'Tuesday page');
      await tester.pump();
      expect(
        find.textContaining('Everything in snailog starts private.'),
        planned == null ? findsOneWidget : findsNothing,
      );
      await shot(tester, planned == null ? 'live-start' : 'live-start-planned');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Start').last);
      await tester.tap(find.widgetWithText(FilledButton, 'Start').last);
      await tester.pumpAndSettle();
      final body =
          verify(() => api.liveCreate(body: captureAny(named: 'body'))).captured.single
              as StartRequest;
      await tester.pumpWidget(const SizedBox());
      return body.visibility;
    }

    expect(await starts(), VisibilityEnum.private);
    final planned = PlannedLive.fromJson({
      'id': 'p1',
      'author': {'handle': 'nala', 'name': 'Nala', 'avatar': null},
      'module': 'journaling',
      'name': 'My evening',
      'starts_at': DateTime.now().add(const Duration(minutes: 5)).toUtc().toIso8601String(),
      'mine': true,
      'waiting': 8,
      'reminded': false,
    });
    expect(await starts(planned: planned), VisibilityEnum.public);
  });

  testWidgets('a private live says so, and nobody is said to watch', (tester) async {
    await loadLetters();
    final api = fakeLive();
    final json = sessionJson(mine: true)..['visibility'] = 'private';
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(json));
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();
    expect(find.text('Private'), findsOneWidget);
    expect(find.bySemanticsLabel('3 watching'), findsNothing);
    expect(find.text('Status'), findsOneWidget);
    await shot(tester, 'live-private');
    await tester.tap(find.byTooltip('Text'));
    await tester.pumpAndSettle();
    expect(find.text('Note'), findsOneWidget);
    expect(find.text('A note for the people watching'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    // And among everyone's, where only its maker finds it.
    await pump(tester, fakeLive(now: [json]), const LiveTab());
    expect(find.text('Private'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('live for 23 m, private, gluing washi')), findsOneWidget);
    await shot(tester, 'live-private-card');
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
        body: any(named: 'body'),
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
    expect(find.text('Status · seen by everyone watching'), findsOneWidget);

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
    verify(
      () => api.liveUpdatesCreate(
        id: sessionId,
        body: any(named: 'body', that: posts('Base layer done')),
      ),
    ).called(1);
  });

  testWidgets('the keyboard leaves all the room above it to the note', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();
    // An 800 high phone, its keyboard taking 300.
    tester.view
      ..physicalSize = const Size(360 * 3, 800 * 3)
      ..viewInsets = const FakeViewPadding(bottom: 300 * 3);
    await tester.pumpAndSettle();
    expect(find.text('Timeline'), findsOneWidget); // nothing to type in with the camera

    await tester.tap(find.byTooltip('Text'));
    await tester.pumpAndSettle();
    final note = find.byKey(const Key('live-note'));
    expect(find.text('Timeline'), findsNothing);
    expect(tester.getSize(note).height, greaterThan(250));
    expect(tester.getBottomLeft(find.text('Post note')).dy, lessThan(500));

    await tester.enterText(note, 'Cutting paper');
    tester.view.resetViewInsets(); // put away
    await tester.pumpAndSettle();
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Cutting paper'), findsOneWidget); // still there

    // Empty and put away, what the note is for stays on top.
    await tester.enterText(note, '');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('A note for the people watching')).dy,
      lessThan(tester.getTopLeft(note).dy + 30),
    );
  });

  testWidgets('a note being written is still there when the phone closed the app', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final phone = await SharedPreferences.getInstance();
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), preferences: phone);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('live-note')), 'Cutting paper');
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    final left = phone.getString('unfinished')!;
    await tester.pumpWidget(const SizedBox());
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await phone.setString('unfinished', left);
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), preferences: phone);
    await tester.pumpAndSettle();
    expect(find.text('Cutting paper'), findsOneWidget);
    expect(find.text('Post note'), findsOneWidget);
    expect(phone.getString('unfinished'), isNull);
  });

  testWidgets('a note can be spoken, corrected, then posted', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    when(
      () => api.liveUpdatesCreate(
        id: sessionId,
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    final speech = FakeSpeech();
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), speech: speech);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Text'));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('live-note'));
    String note() => tester.widget<TextField>(field).controller!.text;
    bool canPost() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Post note')).enabled;
    final mic = tester.getRect(find.byTooltip('Speak your note'));
    final post = tester.getRect(find.widgetWithText(FilledButton, 'Post note'));
    expect(mic.right, lessThan(post.left));
    expect((mic.top, mic.bottom), (post.top, post.bottom)); // the same height

    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bahasa Indonesia'));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'Halo.');
    await tester.tap(find.byTooltip('Speak your note'));
    await tester.pump();
    expect(speech.locale, 'id-ID');
    expect(find.text('Listening… speak now'), findsOneWidget);
    speech.hear('sekarang');
    speech.hear('sekarang tempel wasi');
    await tester.pump();
    expect(note(), 'Halo. sekarang tempel wasi'); // after what was typed, corrected live
    expect(canPost(), isFalse); // not before it's been read over

    await tester.tap(find.byTooltip('Stop listening'));
    await tester.pump();
    expect(speech.stops, 1);
    speech.hear('sekarang tempel wasi dulu'); // the last words, just after stopping
    speech.end(null);
    await tester.pumpAndSettle();
    expect(note(), 'Halo. sekarang tempel wasi dulu');
    expect(find.text('Read it over, then post'), findsOneWidget);
    verifyNever(
      () => api.liveUpdatesCreate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    );

    await tester.enterText(field, 'Halo. Sekarang tempel washi dulu');
    speech.hear('terlambat'); // too late: never over a correction
    expect(note(), 'Halo. Sekarang tempel washi dulu');
    await tester.tap(find.text('Post note'));
    await tester.pumpAndSettle();
    verify(
      () => api.liveUpdatesCreate(
        id: sessionId,
        body: any(named: 'body', that: posts('Halo. Sekarang tempel washi dulu')),
      ),
    ).called(1);
    expect(note(), isEmpty);
  });

  testWidgets('voice input that fails says why, and stops with the stage', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
    final speech = FakeSpeech();
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), speech: speech);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Text'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Speak your note'));
    await tester.pump();
    speech.end(speechProblem('not-allowed'));
    await tester.pump();
    expect(find.textContaining('Allow the microphone'), findsOneWidget);
    await tester.tap(find.byTooltip('Speak your note')); // ready to try again
    await tester.pump();
    speech.hear('satu ' * 200);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byKey(const Key('live-note'))).controller!.text.length,
      500,
    );
    expect(speech.stops, 1); // full
    await tester.tap(find.byTooltip('Camera'));
    await tester.pumpAndSettle();
    expect(speech.cancels, 1); // the microphone never stays on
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
        'creation': {
          'id': creationId,
          'name': 'Tuesday page',
          'kind': 'creation',
          'unit': '',
          'thumbnail': null,
        },
        'material': {
          'id': '01900000-0000-7000-8000-000000000001',
          'name': 'Gold washi',
          'kind': 'consumable',
          'unit': 'roll',
          'thumbnail': null,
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
        'creation': {
          'id': creationId,
          'name': 'Tuesday page',
          'kind': 'creation',
          'unit': '',
          'thumbnail': null,
        },
        'material': {
          'id': '01900000-0000-7000-8000-000000000001',
          'name': 'Gold washi',
          'kind': 'consumable',
          'unit': 'roll',
          'thumbnail': null,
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
    final search = find.byKey(const Key('material-search'));
    final searchHeight = tester.getSize(search).height;
    expect(searchHeight, lessThanOrEqualTo(42)); // compact, and steady while typing
    await tester.enterText(search, 'gold');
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
        usable: any(named: 'usable'),
        tag: any(named: 'tag'),
        q: 'gold',
      ),
    ).called(1);
    expect(tester.getSize(search).height, searchHeight);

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
    expect(find.text('What you used of it is in your stock again.'), findsOneWidget);
    await tester.tap(find.text('Take back'));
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
        usable: any(named: 'usable'),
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
    expect(find.text('Remove this note?'), findsOneWidget);
    verifyNever(() => api.liveUpdatesDestroy(id: sessionId, updateId: 'n-Base layer done'));
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    verify(() => api.liveUpdatesDestroy(id: sessionId, updateId: 'n-Base layer done')).called(1);
  });

  testWidgets('videos are found with their session, played there and deleted', (tester) async {
    await loadLetters();
    final before = VideoPlayerPlatform.instance;
    addTearDown(() => VideoPlayerPlatform.instance = before);
    final players = VideoPlayerPlatform.instance = FakePlayers(lasts: const Duration(minutes: 5));
    final folder = Directory.systemTemp.createTempSync('videos');
    addTearDown(() => folder.deleteSync(recursive: true));
    final store = VideoStore(() async => folder);
    Future<void> kept(String id, String take, DateTime at, {bool heard = true}) async {
      final raw = File('${folder.path}/raw')..writeAsBytesSync(List.filled(2000000, 0));
      await store.take(
        VideoPiece(
          id: id,
          about: aboutLive(take == 'other' ? 'other' : sessionId),
          take: take,
          began: at.millisecondsSinceEpoch,
          ms: 300000,
          heard: heard,
        ),
        raw,
      );
    }

    Future<void> settle() async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    final now = DateTime.now();
    await tester.runAsync(() async {
      await kept('1', 'a', now.subtract(const Duration(minutes: 40)), heard: false);
      await kept('2', 'b', now.subtract(const Duration(minutes: 20)));
      await kept('3', 'b', now.subtract(const Duration(minutes: 5)));
      await kept('4', 'other', now);
    });
    final api = fakeLive();
    var live = true;
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(mine: true, live: live, timeline: [noteEntry('Glue', minutesAgo: 30)]),
      ),
    );
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), videos: store);
    await settle();
    // The last thing added is the video; two pieces of one are one.
    expect(find.textContaining('· 10:00'), findsOneWidget);
    await tester.tap(find.byTooltip('Everything in this session'));
    await settle();
    await tester.tap(find.bySemanticsLabel('2 video'));
    await settle();
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text('5:00'), findsOneWidget);
    expect(find.text('4 MB · With sound'), findsOneWidget);
    expect(find.text('2 MB · Without sound'), findsOneWidget);
    await shot(tester, 'video-list');

    await tester.tap(find.byTooltip('More').first);
    await settle();
    await tester.tap(find.text('Delete'));
    await settle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await settle();
    expect(find.bySemanticsLabel('1 video'), findsOneWidget);
    expect((await tester.runAsync(store.load))!.map((piece) => piece.id), ['1', '4']);
    await tester.pumpWidget(const SizedBox());

    // Over, it's on the timeline of what was made, and plays on the stage.
    live = false;
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), videos: store);
    await settle();
    expect(find.text('2 moments'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('1 video'));
    await settle();
    expect(find.text('2 MB · Without sound'), findsOneWidget);
    await tester.tap(find.text('2 MB · Without sound'));
    await settle();
    expect(find.byType(VideoMoment), findsOneWidget);
    expect(find.byType(FilmView), findsOneWidget);
    expect((players.playing, players.volumes['1']), ('1', 0));
    expect(find.byType(ReplayControls), findsOneWidget);
    expect(find.text('The video has no sound'), findsOneWidget);
    // On to the end: what came after it follows by itself.
    players.ends('1');
    await settle();
    expect(find.text('Glue'), findsOneWidget);
    expect(players.playing, isNull);
    await tester.tap(find.text('Close'));
    await settle();
    expect(find.byType(FilmView), findsNothing);
    expect(find.text('Play all'), findsOneWidget);
    // From the middle of it, by a tap on the timeline.
    final band = tester.getRect(find.byKey(const ValueKey(0)));
    await tester.tapAt(band.centerRight - const Offset(8, 0));
    await settle();
    expect(players.playing, '1');
    expect(players.whereIs('1')!.inSeconds, greaterThan(180));
    await shot(tester, 'video-playing');
    await tester.tap(find.text('Close'));
    await settle();
    await shot(tester, 'video-finished');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sound is found with its session like everything else', (tester) async {
    await loadLetters();
    final folder = Directory.systemTemp.createTempSync('sounds');
    addTearDown(() => folder.deleteSync(recursive: true));
    final store = FileSoundStore(() async => folder);
    final now = DateTime.now();
    Future<void> settle() async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.runAsync(() async {
      for (final (id, minutes, of) in [('a', 40, sessionId), ('b', 9, sessionId), ('c', 1, 'x')]) {
        final from = File('${folder.path}/from')..writeAsStringSync('the sound');
        await store.take(
          SoundPiece(
            id: id,
            about: aboutLive(of),
            began: now.subtract(Duration(minutes: minutes)).millisecondsSinceEpoch,
            ms: 150000,
            levels: Uint8List.fromList(List.generate(300, (i) => 30 + i * 7 % 200)),
          ),
          from,
        );
      }
    });
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(mine: true, live: true, timeline: [noteEntry('Glue', minutesAgo: 30)]),
      ),
    );
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId), sounds: store);
    await settle();
    expect(find.textContaining('Sound · '), findsOneWidget);
    expect(find.textContaining('· 2:30'), findsOneWidget);
    await tester.tap(find.byTooltip('Everything in this session'));
    await settle();
    await tester.tap(find.bySemanticsLabel('2 sound'));
    await settle();
    expect(find.text('2:30 · Only on this phone'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Play').first);
    await settle();
    expect(find.byType(WaveSlider), findsOneWidget);
    await shot(tester, 'sound-list');

    await tester.tap(find.byTooltip('Delete').first);
    await settle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await settle();
    expect(find.bySemanticsLabel('1 sound'), findsOneWidget);
    expect((await tester.runAsync(store.load))!.map((piece) => piece.id), ['a', 'c']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('finishing turns the stage into the page of the creation', (tester) async {
    final api = fakeLive();
    var live = true;
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(mine: true, live: live, timeline: [noteEntry('all done')]),
      ),
    );
    when(() => api.liveFinishCreate(id: sessionId)).thenAnswer((_) async {
      live = false;
      return LiveSessionDetail.fromJson(sessionJson(mine: true, live: false));
    });
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish & publish'));
    await tester.pumpAndSettle();

    verify(() => api.liveFinishCreate(id: sessionId)).called(1);
    expect(find.text('Ended'), findsNothing); // no LIVE badge says it
    expect(find.textContaining('LIVE'), findsNothing);
    expect(find.text('all done'), findsOneWidget);
    expect(find.text('Open the creation'), findsNothing); // this is it
    expect(find.text('Cats everywhere'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('manage $creationId'), findsOneWidget);
  });

  testWidgets('who sees what was made is chosen again as it ends', (tester) async {
    await loadLetters();
    Future<FinishRequest?> ends({required String as, String? choosing, required String by}) async {
      final api = fakeLive();
      var live = true;
      when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
        (_) async => LiveSessionDetail.fromJson(
          sessionJson(mine: true, live: live, timeline: [noteEntry('all done')])
            ..['visibility'] = as,
        ),
      );
      when(
        () => api.liveFinishCreate(
          id: sessionId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async {
        live = false;
        return LiveSessionDetail.fromJson(sessionJson(mine: true, live: false));
      });
      await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Finish'));
      await tester.pumpAndSettle();
      if (choosing == null) await shot(tester, 'live-end-$as');
      if (choosing != null) {
        await tester.tap(find.widgetWithText(ChoiceTile, choosing));
        await tester.pumpAndSettle();
        await shot(tester, 'live-end-$as-$choosing');
      }
      await tester.tap(find.text(by).last);
      await tester.pumpAndSettle();
      final told = verify(
        () => api.liveFinishCreate(
          id: sessionId,
          body: captureAny(named: 'body'),
        ),
      ).captured.single;
      await tester.pumpWidget(const SizedBox());
      return told as FinishRequest?;
    }

    expect(await ends(as: 'private', by: 'Finish, just for me'), isNull);
    expect(await ends(as: 'public', by: 'Finish & publish'), isNull);
    final shown = await ends(as: 'private', choosing: 'Public', by: 'Finish & publish');
    expect(shown?.visibility, VisibilityEnum.public);
    final linked = await ends(as: 'private', choosing: 'Link only', by: 'Finish');
    expect(linked?.visibility, VisibilityEnum.unlisted);
    final hidden = await ends(as: 'public', choosing: 'Private', by: 'Finish, just for me');
    expect(hidden?.visibility, VisibilityEnum.private);
  });

  test('the socket address follows the API, with the token', () {
    final uri = liveSocketUri(sessionId, 'abc');
    expect(uri.scheme, AppConfig.apiBaseUrl.startsWith('https') ? 'wss' : 'ws');
    expect(uri.path, '/ws/live/$sessionId/');
    expect(uri.queryParameters['token'], 'abc');
  });

  testWidgets('my creation made live opens as its session, with a list of each kind', (
    tester,
  ) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          mine: true,
          live: false,
          timeline: [
            noteEntry('base layer', minutesAgo: 20),
            materialEntry(name: 'Gold washi', minutesAgo: 15),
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
    await pump(tester, api, const ItemPage(itemId: creationId), collection: collection);
    await tester.pumpAndSettle();
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.textContaining('3 of 3'), findsOneWidget);
    expect(find.bySemanticsLabel('1 materials'), findsOneWidget);
    expect(
      tester.getRect(find.bySemanticsLabel('1 materials')).top,
      greaterThanOrEqualTo(tester.getRect(find.byType(LiveTimeline)).bottom),
    );
    await tester.tap(find.bySemanticsLabel('2 notes'));
    await tester.pumpAndSettle();
    expect(find.text('Notes 2'), findsOneWidget);
    await tester.tap(find.text('base layer'));
    await tester.pumpAndSettle();
    expect(find.text('Notes 2'), findsNothing);
    expect(find.textContaining('1 of 3'), findsOneWidget);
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
      expect(icon.color, AppTheme.light().colorScheme.onTertiary);
    }

    onStage(5);
    await tester.fling(ruler, const Offset(30, 0), 800); // a short swipe: one back
    await tester.pumpAndSettle();
    onStage(4);
    final drag = await tester.startGesture(tester.getCenter(top())); // on a marker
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

  testWidgets('the stage is 3:4 and upright photos fill it, on any phone', (tester) async {
    final api = fakeLive();
    final photo = {
      ...noteEntry(''),
      'image': 'https://x.test/1.jpg',
      'thumbnail': 'https://x.test/1.t',
    };
    var ratio = 0.5625; // what cameras save
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(
        sessionJson(
          mine: true,
          live: false,
          timeline: [
            {...photo, 'aspect_ratio': ratio},
          ],
        ),
      ),
    );
    Future<Size> stage() async {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The clock and signal are readable on the photo.
      expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
      return tester.getSize(find.byType(LiveMoment));
    }

    BoxFit? fit() => tester
        .widget<Image>(find.descendant(of: find.byType(LiveMoment), matching: find.byType(Image)))
        .fit;

    final size = await stage();
    expect(size.width / size.height, closeTo(3 / 4, 0.001));
    // The timeline takes the rest of the screen.
    expect(tester.getRect(find.byType(TimelineCard)).bottom, 2622 / 3 - 12);
    expect(fit(), BoxFit.cover);

    ratio = 4 / 3;
    await stage();
    expect(fit(), BoxFit.contain);

    // Too low for 3:4: the stage gives way, nothing runs off the screen.
    tester.view.physicalSize = const Size(375 * 3, 667 * 3);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(LiveMoment)).height, lessThan(500));
    expect(tester.getRect(find.byType(LiveTimeline)).bottom, lessThan(667));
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

  testWidgets('moments other than the picked one hang on a dashed line', (tester) async {
    Future<void> show(int entries) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 160,
              child: LiveTimeline(
                start: DateTime.now().subtract(const Duration(minutes: 10)),
                entries: [
                  TimelineEntry.fromJson(noteEntry('first', minutesAgo: 8)),
                  TimelineEntry.fromJson(noteEntry('second', minutesAgo: 2)),
                ].sublist(2 - entries),
                selected: entries - 1,
              ),
            ),
          ),
        ),
      ),
    );
    // Dashes of 4 with gaps of 4, from under the marker (40) to the base (140).
    await show(2);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('moment-lines')), paintsExactlyCountTimes(#drawPoints, 1));

    await show(1); // only the picked one: it has the needle
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('moment-lines')), paintsNothing);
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

  testWidgets('someone watching sends stickers; they float up and are gone', (tester) async {
    final api = fakeLive();
    when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
      (_) async => LiveSessionDetail.fromJson(sessionJson(timeline: [noteEntry('Hello')])),
    );
    when(
      () => api.liveStickersCreate(
        id: sessionId,
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send a sticker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Love the colors'));
    await tester.tap(find.text('Love the colors')); // the tray stays open
    await tester.pumpAndSettle();
    verify(
      () => api.liveStickersCreate(
        id: sessionId,
        body: any(named: 'body'),
      ),
    ).called(2);

    final flying = StreamController<StickerEnumValue>();
    addTearDown(flying.close);
    await tester.pumpWidget(MaterialApp(home: FlyingStickers(flying: flying.stream)));
    flying.add(StickerEnumValue.soNeat);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    final low = tester.getCenter(find.text('So neat!')).dy;
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.getCenter(find.text('So neat!')).dy, lessThan(low));
    await tester.pumpAndSettle();
    expect(find.text('So neat!'), findsNothing);
  });

  group('the video', () {
    LiveVideo video(String state, {String? url}) =>
        LiveVideo.fromJson({'state': state, 'url': url});

    testWidgets('only the maker of a finished session can have one made', (tester) async {
      final api = fakeLive();
      Future<void> open({required bool mine, required bool live}) async {
        when(() => api.liveRetrieve(id: sessionId)).thenAnswer(
          (_) async => LiveSessionDetail.fromJson(
            sessionJson(
              mine: mine,
              live: live,
              timeline: [
                {...noteEntry('Done'), 'image': 'https://x.test/1.jpg', 'aspect_ratio': 1},
              ],
            ),
          ),
        );
        await tester.pumpWidget(const SizedBox());
        await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
        await tester.pumpAndSettle();
      }

      await open(mine: false, live: false);
      expect(find.text('Make a video'), findsNothing);
      await open(mine: true, live: false);
      expect(find.text('Make a video'), findsOneWidget);
    });

    testWidgets('is waited for, then shared', (tester) async {
      final api = fakeLive();
      final answers = [video('making'), video('ready', url: 'https://x.test/v.mp4')];
      when(() => api.liveVideoCreate(id: sessionId)).thenAnswer((_) async => video('making'));
      when(() => api.liveVideoRetrieve(id: sessionId)).thenAnswer((_) async => answers.removeAt(0));
      final shared = <String>[];
      await pump(
        tester,
        api,
        ProviderScope(
          overrides: [shareVideoProvider.overrideWithValue((url, _) async => shared.add(url))],
          child: const LiveVideoPage(sessionId: sessionId),
        ),
      );
      expect(find.text('Gluing it together…'), findsOneWidget);
      await tester.tap(find.text('Share')); // not yet
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      // Nothing here can play it, and it can be shared all the same.
      expect(find.text('It’s ready!'), findsOneWidget);
      expect(shared, isEmpty);
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(shared, ['https://x.test/v.mp4']);
    });

    testWidgets('can be asked for again when it went wrong', (tester) async {
      final api = fakeLive();
      final answers = [video('failed'), video('ready', url: 'https://x.test/v.mp4')];
      when(() => api.liveVideoCreate(id: sessionId)).thenAnswer((_) async => answers.removeAt(0));
      await pump(tester, api, const LiveVideoPage(sessionId: sessionId));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('It’s ready!'), findsOneWidget);
    });
  });

  group('the videos of a month', () {
    Future<void> open(
      WidgetTester tester, {
      required int limit,
      Size? size,
      double text = 1,
    }) async {
      final api = fakeLive();
      final options = RequestOptions();
      when(() => api.liveVideoCreate(id: sessionId)).thenAnswer(
        (_) async => throw DioException(
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: 402),
        ),
      );
      when(api.liveVideosRetrieve).thenAnswer(
        (_) async => VideoAllowance.fromJson({
          'limit': limit,
          'used': limit,
          'pro_limit': 30,
          'renews_at': '2027-01-01T00:00:00Z',
          'made': [
            for (var day = 1; day <= limit; day++)
              {
                'session_id': sessionId,
                'made_at': '2026-12-${'$day'.padLeft(2, '0')}T12:00:00Z',
                'thumbnail': null,
              },
          ],
        }),
      );
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, api, const LiveVideoPage(sessionId: sessionId));
      if (size != null) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
      }
      await tester.pumpAndSettle();
    }

    testWidgets('are used: it says which, and when there are new ones', (tester) async {
      await open(tester, limit: 2);
      expect(find.text("December's videos are used"), findsOneWidget);
      expect(find.textContaining('2 new ones on Jan 1'), findsOneWidget);
      expect(find.text('Dec 1'), findsOneWidget);
      expect(find.text('Dec 2'), findsOneWidget);
      expect(find.text('+28'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('of PRO have no more to offer', (tester) async {
      await open(tester, limit: 30);
      expect(find.textContaining('30 new ones'), findsOneWidget);
      expect(find.text('PRO'), findsNothing);
      expect(find.text('Dec 30'), findsOneWidget);
    });

    testWidgets('fit a small phone with large text', (tester) async {
      await open(tester, limit: 2, size: const Size(320, 520), text: 1.6);
      expect(tester.takeException(), isNull);
    });
  });

  group('without a connection', () {
    DioException offline() =>
        DioException(requestOptions: RequestOptions(), type: DioExceptionType.connectionError);
    When<Future<LiveSessionDetail>> sending(MockLiveClient api) => when(
      () => api.liveUpdatesCreate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    );

    testWidgets('notes wait on the phone, and go once it is back', (tester) async {
      final api = fakeLive();
      var connected = true;
      when(() => api.liveRetrieve(id: sessionId)).thenAnswer((_) async {
        if (!connected) throw offline();
        return LiveSessionDetail.fromJson(sessionJson(mine: true));
      });
      final sent = <(String?, String?)>[];
      sending(api).thenAnswer((call) async {
        if (!connected) throw offline();
        final body = call.namedArguments[#body] as UpdateRequest;
        sent.add((body.note, body.clientId));
        return LiveSessionDetail.fromJson(sessionJson(mine: true));
      });
      await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
      await tester.pumpAndSettle();
      connected = false;
      await tester.tap(find.byTooltip('Text'));
      await tester.pumpAndSettle();
      for (final note in ['First', 'Second']) {
        await tester.enterText(find.byKey(const Key('live-note')), note);
        await tester.tap(find.text('Post note'));
        await tester.pumpAndSettle();
      }
      expect(find.text('No connection · 2 kept, sent later'), findsOneWidget);
      expect(find.text('Post note'), findsOneWidget); // still making

      // Ending it now would leave them behind.
      await tester.tap(find.text('Finish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish & publish'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Still waiting for a connection: 2.'), findsOneWidget);
      verifyNever(() => api.liveFinishCreate(id: any(named: 'id')));

      connected = true;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect([for (final (note, _) in sent) note], ['First', 'Second']);
      expect({for (final (_, id) in sent) id}, hasLength(2));
      expect(find.textContaining('No connection'), findsNothing);
    });

    testWidgets('sent, it stays on the timeline until the session is read again', (tester) async {
      final api = fakeLive();
      final [sent, read] = [Completer<void>(), Completer<void>()];
      String? id;
      when(() => api.liveRetrieve(id: sessionId)).thenAnswer((_) async {
        if (id == null) {
          return LiveSessionDetail.fromJson(
            sessionJson(mine: true, timeline: [noteEntry('Base', minutesAgo: 9)]),
          );
        }
        await read.future;
        return LiveSessionDetail.fromJson(
          sessionJson(
            mine: true,
            timeline: [
              noteEntry('Base', minutesAgo: 9),
              {...noteEntry('Washi', minutesAgo: 0), 'id': id},
            ],
          ),
        );
      });
      sending(api).thenAnswer((call) async {
        await sent.future;
        id = (call.namedArguments[#body] as UpdateRequest).clientId;
        return LiveSessionDetail.fromJson(sessionJson(mine: true));
      });
      await pump(tester, api, const LiveSessionPage(sessionId: sessionId));
      await tester.pumpAndSettle();
      List<String> notes() => [
        for (final entry in tester.widget<LiveTimeline>(find.byType(LiveTimeline)).entries)
          entry.note,
      ];
      expect(notes(), ['Base']);
      final app = ProviderScope.containerOf(tester.element(find.byType(LiveSessionPage)));
      unawaited(app.read(liveOutboxProvider.notifier).add(sessionId, note: 'Washi'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(notes(), ['Base', 'Washi']);
      sent.complete();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(notes(), ['Base', 'Washi']);
      }
      expect(app.read(liveOutboxProvider).sent, hasLength(1));
      read.complete();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(notes(), ['Base', 'Washi']);
      }
      expect(app.read(liveOutboxProvider).sent, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    test('what the server refuses is said, and not tried again', () async {
      final api = fakeLive();
      sending(api).thenAnswer(
        (_) async => throw DioException(
          requestOptions: RequestOptions(),
          response: Response(
            requestOptions: RequestOptions(),
            statusCode: 400,
            data: ['This session has ended.'],
          ),
        ),
      );
      final container = ProviderContainer(overrides: [liveApiProvider.overrideWithValue(api)]);
      addTearDown(container.dispose);
      await expectLater(
        container.read(liveOutboxProvider.notifier).add(sessionId, note: 'Late'),
        throwsA(isA<DioException>()),
      );
      expect(container.read(liveOutboxProvider).waiting, isEmpty);
    });

    test('a photo is made ready once, however often it has to be sent', () async {
      final api = fakeLive();
      final uploader = _FakeUploader();
      final sent = <UpdateRequest>[];
      sending(api).thenAnswer((call) async {
        sent.add(call.namedArguments[#body] as UpdateRequest);
        return LiveSessionDetail.fromJson(sessionJson(mine: true));
      });
      final container = ProviderContainer(
        overrides: [
          liveApiProvider.overrideWithValue(api),
          photoUploaderProvider.overrideWithValue(uploader),
        ],
      );
      addTearDown(container.dispose);
      final outbox = container.read(liveOutboxProvider.notifier);
      await outbox.add(sessionId, photo: XFile.fromData(Uint8List(3), name: 'a.jpg'));
      await outbox.send();
      expect(container.read(liveOutboxProvider).waiting, hasLength(1));
      expect(sent, isEmpty);

      uploader.connected = true;
      await outbox.send();
      expect(container.read(liveOutboxProvider).waiting, isEmpty);
      expect(sent.single.photo, 'token-3');
      expect(uploader.prepared, 1);
    });

    test('a video grows while it waits, and is one moment', () async {
      final api = fakeLive();
      final uploader = _FakeUploader();
      final sent = <UpdateRequest>[];
      Completer<void>? slow;
      sending(api).thenAnswer((call) async {
        sent.add(call.namedArguments[#body] as UpdateRequest);
        await slow?.future;
        return LiveSessionDetail.fromJson(sessionJson(mine: true));
      });
      final taken = <String>[];
      when(
        () => api.liveUpdatesDestroy(
          id: any(named: 'id'),
          updateId: any(named: 'updateId'),
        ),
      ).thenAnswer((call) async => taken.add(call.namedArguments[#updateId] as String));
      final folder = Directory.systemTemp.createTempSync('outbox');
      addTearDown(() => folder.deleteSync(recursive: true));
      final container = ProviderContainer(
        overrides: [
          liveApiProvider.overrideWithValue(api),
          photoUploaderProvider.overrideWithValue(uploader),
          tokenStorageProvider.overrideWithValue(_NoTokens()),
          outboxStoreProvider.overrideWithValue(FileOutboxStore(() async => folder)),
        ],
      );
      addTearDown(container.dispose);
      final outbox = container.read(liveOutboxProvider.notifier);
      Future<void> film(int minutes, {bool going = true, int still = 0}) => outbox.film(
        sessionId,
        id: 'v',
        at: DateTime.utc(2026, 12, 30, 9),
        video: (ms: minutes * 60000, heard: true, going: going, parts: [0, minutes * 60000]),
        still: still == 0 ? null : Uint8List(still),
      );
      // Without a connection: only as long as it is in the end, with its last still.
      await film(5, still: 5);
      await outbox.send();
      await film(10, still: 6);
      await film(12, going: false);
      expect(container.read(liveOutboxProvider).waiting, hasLength(1));
      expect(await FileOutboxStore(() async => folder).load(), hasLength(1));
      expect(sent, isEmpty);
      uploader.connected = true;
      await outbox.send();
      expect(sent, hasLength(1));
      expect((sent.single.clientId, sent.single.videoMs), ('v', 12 * 60000));
      expect((sent.single.photo, sent.single.videoGoing), ('token-6', false));
      expect(sent.single.videoParts, [0, 12 * 60000]);
      expect(container.read(liveOutboxProvider).waiting, isEmpty);
      expect(folder.listSync(), isEmpty);

      // It grows while it's on its way: that goes there after it, and nothing gets lost.
      slow = Completer();
      await film(15, still: 7);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await film(20, still: 8);
      slow.complete();
      await outbox.send();
      expect([for (final one in sent) one.videoMs], [12 * 60000, 15 * 60000, 20 * 60000]);
      expect(sent.last.photo, 'token-8');
      expect(folder.listSync(), isEmpty);

      // The server had it already: it's told when what's new of it is taken back.
      uploader.connected = false;
      await film(25, still: 9);
      await outbox.send();
      await container.read(liveActionsProvider).removeUpdate(sessionId, 'v');
      expect(taken, ['v']);
      expect(container.read(liveOutboxProvider).waiting, isEmpty);
    });

    test('photos and notes outlive the app, in order', () async {
      final folder = await Directory.systemTemp.createTemp('outbox');
      addTearDown(() => folder.delete(recursive: true));
      FileOutboxStore open() => FileOutboxStore(() async => folder);
      PendingMoment moment(String id, int minute, {String? note, String? photo}) => PendingMoment(
        id: id,
        sessionId: sessionId,
        at: DateTime.utc(2026, 12, 25, 10, minute),
        note: note,
        photoName: photo,
      );
      await open().save(moment('b', 2, photo: 'b.jpg'), Uint8List.fromList([1, 2, 3]));
      await open().save(moment('a', 1, note: 'Halo'), null);
      final kept = await open().load();
      expect(
        [for (final one in kept) (one.id, one.note, one.at.minute)],
        [('a', 'Halo', 1), ('b', null, 2)],
      );
      expect(await open().photo(kept.last), [1, 2, 3]);
      await open().remove('b');
      expect(await open().load(), hasLength(1));
      expect(folder.listSync(), hasLength(1));
    });
  });
}
