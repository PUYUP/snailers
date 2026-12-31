import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart' hide Replay;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart' show recordedPagesProvider;
import 'package:snailog_core/src/features/feed/presentation/feed_card.dart';
import 'package:snailog_core/src/features/feed/presentation/page_detail.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/presentation/live_session_page.dart';
import 'package:snailog_core/src/features/sound/share/excerpts_page.dart';
import 'package:snailog_core/src/features/sound/share/share_wish.dart';
import 'package:snailog_core/src/features/sound/share/sharing.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_saved_page.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sound_voice.dart';
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/features/sound/sounds_page.dart';
import 'package:snailog_core/src/features/sound/two/arrivals.dart' show soundFilesProvider;
import 'package:snailog_core/src/routing/router.dart' show Routes;
import 'package:snailog_core/src/theme/app_theme.dart';

import 'live_test.dart'
    show MockLiveClient, creationId, materialEntry, noteEntry, sessionId, sessionJson;
import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/fake_shares.dart';
import 'support/fake_sound.dart';
import 'support/shots.dart';

class _In extends AuthController {
  @override
  Future<AuthStatus> build() async => AuthStatus.signedIn;
}

class _NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

/// Each recording is a small file, to be sent.
class _WithFiles extends MemorySoundStore {
  _WithFiles(this.folder);

  final Directory folder;

  @override
  Future<File?> file(String id) async => await super.file(id) == null
      ? null
      : (File('${folder.path}/$id.m4a')..writeAsBytesSync(Uint8List(64)));
}

Map<String, Object?> proJson(bool sound) => {
  'on_sale': true,
  'member': sound,
  'customer': 'c',
  'until': null,
  'renews': sound,
  'trial': false,
  'plan': '',
  'store': '',
  'sound': sound,
  'sound_on_sale': true,
};

void main() {
  late MemorySoundStore store;
  late FakeVoice voice;
  late MockLiveClient live;
  late ShareServer server;
  late Directory folder;
  late List<(SoundAbout?, List<SoundPiece>)> cut;

  setUpAll(loadLetters);
  setUp(() {
    folder = Directory.systemTemp.createTempSync('shares');
    store = _WithFiles(folder);
    voice = FakeVoice();
    live = MockLiveClient();
    server = ShareServer();
    cut = [];
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Uint8List levels(int seconds) =>
      Uint8List.fromList([for (var i = 0; i < seconds * 2; i++) 40 + (i * 7919) % 180]);

  SoundPiece piece(String id, DateTime at, {SoundAbout? about, int minutes = 12}) => SoundPiece(
    id: id,
    about: about ?? aboutLive(sessionId),
    title: 'Tuesday page',
    began: at.millisecondsSinceEpoch,
    ms: minutes * 60000,
    levels: levels(minutes * 60),
  );

  Future<void> pump(WidgetTester tester, Widget home, {FeedItem? item, bool? sound}) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    SharedPreferences.setMockInitialValues({if (sound != null) 'pro': jsonEncode(proJson(sound))});
    final preferences = await SharedPreferences.getInstance();
    final feed = fakeFeed();
    when(() => feed.feedRetrieve(id: any(named: 'id'))).thenAnswer(
      (_) async =>
          item ??
          FeedItem.fromJson(feedItemJson(id: creationId, liveSessionId: sessionId, hasSound: true)),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => home),
        GoRoute(path: Routes.pro, builder: (_, _) => const Text('PRO is this')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_In.new),
          liveApiProvider.overrideWithValue(live),
          feedApiProvider.overrideWithValue(feed),
          collectionApiProvider.overrideWithValue(emptyCollection()),
          tokenStorageProvider.overrideWithValue(_NoTokens()),
          preferencesProvider.overrideWithValue(preferences),
          soundStoreProvider.overrideWith((ref) async => store),
          soundVoiceProvider.overrideWithValue(() => voice),
          snailogApiProvider.overrideWithValue(server.api),
          soundFilesProvider.overrideWithValue(server.net),
          soundScissorsProvider.overrideWithValue((store, parts, to) async {
            cut.add((parts.first.about, parts));
            to.writeAsBytesSync(List.filled(64, 1));
            var at = 0;
            return [
              for (final part in parts)
                (at: (at += part.ms) - part.ms, began: part.began, ms: part.ms),
            ];
          }),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Over something else, as it's opened in the app.
  Future<void> pumpOver(WidgetTester tester, List<SoundOf> sounds, {bool? sound}) async {
    await pump(
      tester,
      sound: sound,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).push<void>(SoundSavedPage.route(sounds)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Files are made in the time that takes.
  /// [gone]: files are really written meanwhile, which takes longer on a busy computer.
  Future<void> settle(WidgetTester tester, [int times = 8, Finder? gone]) async {
    for (var i = 0; i < times || i < 150 && gone != null && gone.evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  void session(List<Map<String, Object?>> timeline, {bool mine = true}) =>
      when(() => live.liveRetrieve(id: sessionId)).thenAnswer(
        (_) async =>
            LiveSessionDetail.fromJson(sessionJson(mine: mine, live: false, timeline: timeline)),
      );

  final start = DateTime.now().subtract(const Duration(minutes: 23));
  final minute = start.add(const Duration(minutes: 1));

  testWidgets('after a session its maker chooses who hears it, step by step', (tester) async {
    server.seen.add(sessionId);
    store.pieces['a'] = piece('a', minute, minutes: 20);
    session([
      noteEntry('first pen', minutesAgo: 20),
      materialEntry(name: 'Leaf washi', minutesAgo: 16),
      noteEntry('tearing paper', minutesAgo: 14),
      noteEntry('coffee, rain', minutesAgo: 10),
      noteEntry('almost there', minutesAgo: 5),
    ]);
    final sound = SoundOf(aboutLive(sessionId), store.pieces.values);
    await pumpOver(tester, [sound]);
    expect(find.text('Who can hear it?'), findsOneWidget);
    expect(find.text('Keep it for me'), findsOneWidget);
    expect(find.textContaining('Creations you can share this month: 2.'), findsOneWidget);
    await shot(tester, 'share-who');
    await tester.ensureVisible(find.text('Excerpts of every step'));
    await tester.pump();
    await tester.tap(find.text('Excerpts of every step'));
    await tester.pump();
    await tester.tap(find.text('Choose excerpts'));
    await settle(tester);
    expect(find.text('Share excerpts (5)'), findsOneWidget);
    expect(find.text('Excerpts: 5 · 1:15'), findsOneWidget);
    expect(find.textContaining('Leaf washi'), findsOneWidget);
    await shot(tester, 'share-choose');

    // Heard first, from its place in the recording.
    await tester.tap(find.byTooltip('Play').at(2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // The moments are from when the page was opened, the sound from a little before.
    expect(voice.playing!.from, closeTo(8 * 60000 - 10000, 5000));
    await tester.tap(find.byType(Switch).at(1));
    await tester.pump();
    await tester.tap(find.text('Share excerpts (4)'));
    await settle(tester, 8, find.byType(ExcerptsPage));
    expect(find.byType(ExcerptsPage), findsNothing);
    expect(cut.single.$2, hasLength(4));
    expect(server.shares[sessionId]!['ms'], 60000);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what’s shared can be taken back, and shows how it is', (tester) async {
    server
      ..put('live', sessionId)
      ..counted.add(sessionId);
    store.pieces['a'] = piece('a', minute);
    session([noteEntry('first pen', minutesAgo: 20)]);
    await pumpOver(tester, [SoundOf(aboutLive(sessionId), store.pieces.values)]);
    expect(find.text('Excerpts shared.'), findsOneWidget);
    expect(find.text('Choose excerpts'), findsOneWidget);
    await tester.ensureVisible(find.text('Only me'));
    await tester.pump();
    await tester.tap(find.text('Only me'));
    await tester.pump();
    await tester.tap(find.text('Keep it for me'));
    await settle(tester);
    expect(server.shares, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with nothing left this month there’s PRO', (tester) async {
    server.counted.addAll(['x', 'y']);
    store.pieces['a'] = piece('a', minute);
    session([noteEntry('first pen', minutesAgo: 20)]);
    await pumpOver(tester, [SoundOf(aboutLive(sessionId), store.pieces.values)]);
    await tester.ensureVisible(find.text('Excerpts of every step'));
    await tester.pump();
    await tester.tap(find.text('Excerpts of every step'));
    await tester.pump();
    expect(find.textContaining('With PRO there’s no limit.'), findsOneWidget);
    await shot(tester, 'share-pro');
    await tester.tap(find.text('See PRO'));
    await settle(tester, 4);
    expect(find.text('PRO is this'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('of hundreds of steps some are chosen, and the others can be found', (tester) async {
    store.pieces['a'] = piece('a', minute, minutes: 20);
    session([
      for (var i = 0; i < 300; i++)
        {
          ...noteEntry('step $i'),
          'at': minute.add(Duration(seconds: 12 + i * 4)).toIso8601String(),
        },
    ]);
    await pump(tester, ExcerptsPage([SoundOf(aboutLive(sessionId), store.pieces.values)]));
    await settle(tester);
    expect(find.text('Share excerpts (8)'), findsOneWidget);
    expect(find.byType(Switch).evaluate().length, lessThan(30));
    await tester.tap(find.textContaining('Turned on'));
    await tester.pump();
    expect(find.text('step 0'), findsOneWidget);
    expect(find.text('step 1'), findsNothing);
    await shot(tester, 'share-hundreds');
    await tester.tap(find.text('Turn all off'));
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Share excerpts (0)'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Choose for me'));
    await tester.pump();
    expect(find.text('Share excerpts (8)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  List<Map<String, Object?>> heardParts(List<DateTime> at) => [
    for (final (index, one) in at.indexed)
      {
        'at': index * 15000,
        'began': one.millisecondsSinceEpoch,
        'ms': 15000,
        'url': 'http://x/files/one.m4a?signed',
        'file': 'one.m4a',
      },
  ];

  testWidgets('others hear a step from the stage, and the ones after it', (tester) async {
    session([
      noteEntry('tea first', minutesAgo: 20),
      noteEntry('flowers', minutesAgo: 16),
      noteEntry('almost there', minutesAgo: 14),
    ], mine: false);
    DateTime ago(int minutes) => DateTime.now().subtract(Duration(minutes: minutes, seconds: 10));
    server.heard = [
      {
        'page': 0,
        'heard': 'excerpts',
        'ms': 30000,
        'levels': base64Encode(levels(30)),
        'parts': heardParts([ago(20), ago(14)]),
      },
    ];
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    await settle(tester, 3);
    expect(find.text('Hear this step'), findsOneWidget);
    await shot(tester, 'share-stage');
    await tester.tap(find.text('Hear this step'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    // The last one is on the stage, and it's that one from its beginning.
    expect(voice.playing!.from, closeTo(15000, 1500));
    expect(find.textContaining('3 of 3'), findsOneWidget);
    await shot(tester, 'share-stage-heard');
    await tester.tap(find.byTooltip('Step before'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('1 of 3'), findsOneWidget);
    expect(voice.playing!.from, lessThan(1500));
    await tester.tap(find.text('Close the sound'));
    await tester.pump(const Duration(milliseconds: 500));
    // Of the second nothing was shared.
    await tester.tap(find.byTooltip('Later moment'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Play with sound'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a digital page can be heard being made, and its card says so', (tester) async {
    final item = FeedItem.fromJson(
      feedItemJson(
        id: creationId,
        kind: 'page',
        hasSound: true,
        photos: [
          {
            'id': 'p1',
            'image': 'https://x/1.jpg',
            'thumbnail': 'https://x/1s.jpg',
            'aspect_ratio': 0.7,
            'caption': '',
          },
        ],
      ),
    );
    server.heard = [
      {
        'page': 0,
        'heard': 'excerpts',
        'ms': 15000,
        'levels': base64Encode(levels(15)),
        'parts': heardParts([minute]),
      },
    ];
    await pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(child: FeedCard(item: item)),
      ),
    );
    expect(find.text('With sound'), findsOneWidget);
    await shot(tester, 'share-card');
    await tester.pumpWidget(const SizedBox());

    await pump(
      tester,
      ProviderScope(
        overrides: [
          shownPagesProvider.overrideWith(
            (ref, id) async => [
              const ShownPage(
                recorded: false,
                minutes: 12,
                making: null,
                layout: {},
                used: [],
                swatches: null,
              ),
            ],
          ),
        ],
        child: PageDetail(item: item),
      ),
    );
    await settle(tester, 3);
    await shot(tester, 'share-page');
    await tester.tap(find.text('Hear it being made'));
    await settle(tester, 4);
    expect(voice.playing!.from, 0);
    expect(find.text('The sound as it was'), findsOneWidget);
    await shot(tester, 'share-page-heard');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with their own page in the feed its maker finds all that was recorded', (
    tester,
  ) async {
    final item = FeedItem.fromJson({
      ...feedItemJson(
        id: creationId,
        kind: 'page',
        photos: [
          {
            'id': 'p1',
            'image': 'https://x/1.jpg',
            'thumbnail': 'https://x/1s.jpg',
            'aspect_ratio': 0.7,
            'caption': '',
          },
        ],
      ),
      'mine': true,
    });
    store.pieces['a'] = piece('a', start, about: aboutPage('page-1'));
    await pump(
      tester,
      ProviderScope(
        overrides: [
          recordedPagesProvider.overrideWith((ref, id) async => ['page-1']),
          shownPagesProvider.overrideWith(
            (ref, id) async => [
              const ShownPage(
                recorded: false,
                minutes: 12,
                making: null,
                layout: {},
                used: [],
                swatches: null,
              ),
            ],
          ),
        ],
        child: PageDetail(item: item),
      ),
    );
    await settle(tester, 3);
    expect(find.text('Hear it being made'), findsNothing);
    await shot(tester, 'own-page');
    await tester.tap(find.text('Recording · 12:00'));
    await settle(tester, 4);
    expect(find.text('Watch it with the sound'), findsOneWidget);
    expect(find.text('Recordings in this journal'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('among hundreds of recordings the shared ones are found, also from elsewhere', (
    tester,
  ) async {
    server.limit = null;
    for (var i = 0; i < 300; i++) {
      store.pieces['$i'] = piece(
        '$i',
        minute.subtract(Duration(days: i)),
        about: aboutLive('s$i'),
        minutes: 2,
      );
      if (i % 3 == 0) server.put('live', 's$i');
    }
    for (var i = 0; i < 120; i++) {
      server.put('page', 'old$i', title: 'Old phone $i');
    }
    store.kept['w'] = jsonEncode(
      ShareWish(
        id: 'w',
        about: aboutLive('s1'),
        parts: const [(at: 0, began: 1, ms: 5000)],
        held: ShareHold.usedUp,
      ).toJson(),
    );
    await pump(tester, const SoundsPage());
    await settle(tester, 3);
    expect(find.textContaining('Recordings: 300'), findsOneWidget);
    expect(find.text('Excerpts shared'), findsWidgets);
    expect(find.text('Not shared yet: this month’s are used up'), findsOneWidget);
    await shot(tester, 'share-list');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Shared'));
    await tester.pump();
    expect(find.textContaining('Recordings: 101'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'old phone 7');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Shared, and not on this phone'), findsOneWidget);
    expect(find.text('Old phone 79'), findsOneWidget);
    await shot(tester, 'share-away');
    await tester.tap(find.text('Stop sharing').first);
    await settle(tester, 4);
    await shot(tester, 'as8');
    expect(server.shares.length, 220);
    await tester.tap(find.widgetWithText(FilledButton, 'Stop sharing'));
    await settle(tester, 4);
    expect(server.shares.length, 219);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a full session is shared with PRO + Recording, and leads there without', (
    tester,
  ) async {
    server.seen.add(sessionId);
    store.pieces['a'] = piece('a', minute, minutes: 47);
    session([noteEntry('first pen', minutesAgo: 20)]);
    final all = [SoundOf(aboutLive(sessionId), store.pieces.values)];
    await pumpOver(tester, all, sound: false);
    expect(find.text('Only on this phone'), findsOneWidget);
    expect(find.text('Keep it in the cloud too'), findsOneWidget);
    await tester.ensureVisible(find.text('Full session'));
    await tester.pump();
    await tester.tap(find.text('Full session'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await shot(tester, 'cloud-who');
    await tester.tap(find.text('See PRO + Recording'));
    await settle(tester, 4);
    expect(find.text('PRO is this'), findsOneWidget);
    expect(server.shares, isEmpty);
    await tester.pumpWidget(const SizedBox());

    await pumpOver(tester, all, sound: true);
    await tester.ensureVisible(find.text('Full session'));
    await tester.pump();
    await tester.tap(find.text('Full session'));
    await tester.pump();
    await tester.tap(find.text('Share the full session'));
    await settle(tester);
    expect(server.cloud.keys, ['a']);
    expect(server.shares[sessionId]!['heard'], 'full');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hundreds of recordings, here and in the cloud', (tester) async {
    for (var i = 0; i < 300; i++) {
      final at = DateTime(2026, 12, 27, 9).subtract(Duration(days: i));
      store.pieces['$i'] = piece(
        '$i',
        at,
        about: aboutLive('s$i'),
      ).but(cloud: i % 3 == 0 ? CloudPlace.none : CloudPlace.kept, here: i % 3 != 1);
      if (i % 3 != 0) {
        server.cloud['$i'] = {
          'id': '$i',
          'kind': 'live',
          'about': 's$i',
          'title': 'Tuesday page',
          'began': at.millisecondsSinceEpoch,
          'ms': 720000,
          'size': 64,
          'levels': '',
        };
        server.files['/files/whole-$i'] = Uint8List(64);
      }
    }
    store.notes['cloud'] = '{"used": 151200000, "most": 1800000000, "all": false, "gone": []}';
    await pump(tester, const SoundsPage(), sound: true);
    await settle(tester, 2);
    expect(find.text('42 of 500 hours in the cloud'), findsOneWidget);
    expect(find.text('Only on this phone'), findsWidgets);
    expect(find.text('In the cloud'), findsWidgets);
    expect(find.text('On this phone and in the cloud'), findsWidgets);
    await shot(tester, 'cloud-list');

    Future<void> only(String label, int count) async {
      final chip = find.widgetWithText(ChoiceChip, label);
      await tester.ensureVisible(chip);
      await tester.pump();
      await tester.tap(chip);
      await tester.pump();
      expect(find.textContaining('Recordings: $count '), findsOneWidget);
    }

    await only('In the cloud', 200);
    await only('On this phone', 200);
    await only('All', 300);

    // Deleted from the phone alone, and fetched again.
    Future<void> menu(int row, String what) async {
      await tester.ensureVisible(find.byKey(ValueKey(aboutLive('s$row'))));
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey(aboutLive('s$row'))),
          matching: find.byTooltip('More'),
        ),
      );
      await settle(tester, 4);
      await tester.tap(find.text(what));
      await settle(tester, 4);
    }

    await menu(2, 'Delete');
    await shot(tester, 'cloud-delete');
    await tester.tap(find.text('Only from this phone'));
    await settle(tester, 4);
    expect((store.pieces['2']!.here, server.cloud.containsKey('2')), (false, true));
    await menu(2, 'Keep it on this phone too');
    await settle(tester, 12);
    expect(store.pieces['2']!.here, isTrue);
    await menu(2, 'Delete');
    await tester.tap(find.text('Everywhere'));
    await settle(tester, 6);
    expect((store.pieces['2'], server.cloud.containsKey('2')), (null, false));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('once the plan is over, what is in the cloud stays', (tester) async {
    store.pieces['a'] = piece('a', minute).but(cloud: CloudPlace.kept, here: false);
    server.cloud['a'] = {
      'id': 'a',
      'kind': 'live',
      'about': sessionId,
      'title': 'Tuesday page',
      'began': minute.millisecondsSinceEpoch,
      'ms': 720000,
      'size': 64,
      'levels': '',
    };
    server.plan = false;
    await pump(tester, const SoundsPage(), sound: false);
    await settle(tester, 2);
    expect(find.textContaining('PRO + Recording is over'), findsOneWidget);
    await tester.tap(find.byTooltip('Play'));
    await settle(tester, 3);
    expect(voice.playing!.id, 'a');
    await shot(tester, 'cloud-over');
    await tester.pumpWidget(const SizedBox());
  });
}
