import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart' hide Replay;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/live/application/live_outbox.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/application/speech_input.dart';
import 'package:snailog_core/src/features/video/stage_camera.dart' show camerasProvider;
import 'package:snailog_core/src/features/live/presentation/live_session_page.dart';
import 'package:snailog_core/src/features/live/presentation/live_timeline.dart';
import 'package:snailog_core/src/features/sound/microphone.dart';
import 'package:snailog_core/src/features/sound/record_button.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sound_voice.dart';
import 'package:snailog_core/src/features/sound/sound_widgets.dart'
    show ListeningShell, PlayButton, ReplayControls;
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/features/sound/sounds_page.dart';
import 'package:snailog_core/src/routing/router.dart' show Routes;
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_test.dart'
    show FakeSpeech, MockLiveClient, creationId, noteEntry, sessionId, sessionJson;
import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/fake_sound.dart';
import 'support/shots.dart';

class _NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

void main() {
  late FakeMicrophone mic;
  late MemorySoundStore store;
  late FakeVoice voice;
  late MockLiveClient api;
  late FakeSpeech speech;

  setUpAll(() {
    registerFallbackValue(const UpdateRequest());
    return loadLetters();
  });
  setUp(() {
    mic = FakeMicrophone();
    store = MemorySoundStore();
    voice = FakeVoice();
    api = MockLiveClient();
    speech = FakeSpeech();
  });

  /// So long is heard, some loud and some not.
  Future<void> hear(WidgetTester tester, int seconds) async {
    for (var i = 0; i < seconds * 5; i++) {
      mic.loud = 0.25 + 0.7 * ((i * 7919) % 13) / 13;
      mic.hear(adts(6));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  SoundPiece piece(
    String id, {
    required DateTime at,
    SoundAbout? about,
    String title = 'Tuesday page',
    int minutes = 10,
  }) => SoundPiece(
    id: id,
    about: about ?? aboutLive(sessionId),
    title: title,
    began: at.millisecondsSinceEpoch,
    ms: minutes * 60000,
    levels: Uint8List.fromList([for (var i = 0; i < minutes * 120; i++) 40 + (i * 7919) % 180]),
  );

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final feed = fakeFeed();
    when(() => feed.feedRetrieve(id: any(named: 'id'))).thenAnswer(
      (_) async =>
          FeedItem.fromJson({...feedItemJson(id: creationId), 'live_session_id': sessionId}),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => home),
        GoRoute(path: '/live/sessions/:id', builder: (_, _) => const Text('the session')),
        GoRoute(path: Routes.sounds, builder: (_, _) => const Text('the recordings')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          liveApiProvider.overrideWithValue(api),
          feedApiProvider.overrideWithValue(feed),
          collectionApiProvider.overrideWithValue(emptyCollection()),
          tokenStorageProvider.overrideWithValue(_NoTokens()),
          camerasProvider.overrideWithValue(() async => []),
          preferencesProvider.overrideWithValue(preferences),
          microphoneProvider.overrideWithValue(mic),
          speechInputProvider.overrideWithValue(speech),
          soundStoreProvider.overrideWith((ref) async => store),
          // Each player has one of its own; the newest is the one that's heard.
          soundVoiceProvider.overrideWithValue(() => voice = FakeVoice()),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  void session(Map<String, Object?> json) =>
      when(() => api.liveRetrieve(id: sessionId))
          .thenAnswer((_) async => LiveSessionDetail.fromJson(json));

  testWidgets('one tap on the shell records; once more shows what can be done with it', (
    tester,
  ) async {
    session(sessionJson(mine: true, timeline: [noteEntry('tea first', minutesAgo: 5)]));
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    expect(find.text('Record'), findsOneWidget);
    await shot(tester, 'rec-idle');
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump();
    expect(mic.isOpen, isTrue);
    await hear(tester, 12);
    expect(find.text('0:11'), findsOneWidget);
    await shot(tester, 'rec-on');

    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Whoever watches live doesn’t hear this'), findsOneWidget);
    await shot(tester, 'rec-panel');
    await tester.tap(find.text('Pause'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(mic.isOpen, isFalse);
    await shot(tester, 'rec-paused');
    await tester.tap(find.text('Resume'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(mic.isOpen, isTrue);
    await hear(tester, 2);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    // Where it was stopped it can be heard.
    expect(mic.isOpen, isFalse);
    expect(find.text('Recorded so far'), findsOneWidget);
    expect(store.pieces.values.map((one) => one.about), everyElement(aboutLive(sessionId)));
    await shot(tester, 'rec-so-far');
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(voice.playing, isNotNull);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(voice.playing, isNull);
    expect(find.text('0:13'), findsOneWidget);
    await shot(tester, 'rec-kept');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('whoever comes back finds what was recorded, and goes on with it', (tester) async {
    session(sessionJson(mine: true, timeline: [noteEntry('tea first', minutesAgo: 5)]));
    store.pieces['before'] = SoundPiece(
      id: 'before',
      about: aboutLive(sessionId),
      title: 'Tuesday page',
      began: DateTime.now().subtract(const Duration(minutes: 4)).millisecondsSinceEpoch,
      ms: 42000,
      levels: Uint8List.fromList([for (var i = 0; i < 84; i++) 40 + (i * 7919) % 180]),
    );
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    // It says how much there is, in place of what the shell is for.
    expect(find.text('Record'), findsNothing);
    expect(find.text('0:42'), findsOneWidget);
    expect(find.bySemanticsLabel('Recorded so far: 0:42'), findsOneWidget);
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(mic.isOpen, isFalse);
    expect(find.text('Recorded so far'), findsOneWidget);
    await shot(tester, 'rec-back');
    await tester.tap(find.text('Go on recording'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(mic.isOpen, isTrue);
    // At the shell; the timeline counts too.
    Finder shell(String time) =>
        find.descendant(of: find.byType(StageRecordButton), matching: find.text(time));
    expect(shell('0:42'), findsOneWidget);
    await hear(tester, 5);
    expect(shell('0:46'), findsOneWidget);
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('0:42 of it is from before'), findsOneWidget);
    await shot(tester, 'rec-panel-on');
    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    // Both of them, one after the other.
    expect(find.text('0:46'), findsWidgets);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(voice.playing!.id, 'before');
    await tester.tap(find.text('All recordings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(voice.playing, isNull);
    expect(find.text('the recordings'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with not a moment of sound there’s nothing to show', (tester) async {
    session(sessionJson(mine: true));
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Stop'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Recorded so far'), findsNothing);
    expect(find.text('Record'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('whoever leaves the live page stops the recording, and begins again themselves', (
    tester,
  ) async {
    session(sessionJson(mine: true));
    await pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => const LiveSessionPage(sessionId: sessionId)),
            ),
            child: const Text('go live'),
          ),
        ),
      ),
    );
    Future<void> wait() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.tap(find.text('go live'));
    await wait();
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump();
    await hear(tester, 3);
    expect(mic.isOpen, isTrue);
    Navigator.pop(tester.element(find.byType(LiveSessionPage)));
    await wait();
    expect(mic.isOpen, isFalse);
    expect(mic.awake, isFalse);
    expect(find.text('Your sound is kept on this phone.'), findsOneWidget);
    expect(store.pieces, hasLength(1));

    await tester.tap(find.text('Listen'));
    await wait();
    expect(find.text('Your sound is in the shell'), findsOneWidget);
    await shot(tester, 'rec-saved');
    await tester.tap(find.text('Keep it for me'));
    await wait();

    await tester.tap(find.text('go live'));
    await wait();
    expect(mic.isOpen, isFalse);
    expect(find.text('0:02'), findsOneWidget);
    // Gone again before the microphone was there: it doesn't begin after all.
    await tester.tap(find.byType(StageRecordButton));
    await wait();
    await tester.tap(find.text('Go on recording'));
    await tester.pump();
    Navigator.pop(tester.element(find.byType(LiveSessionPage)));
    await wait();
    expect(mic.isOpen, isFalse);
    expect(mic.awake, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dictating a note, the recording makes way', (tester) async {
    session(sessionJson(mine: true));
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump();
    await hear(tester, 2);
    await tester.tap(find.byTooltip('Text'));
    await tester.pump();
    await tester.tap(find.byTooltip('Speak your note'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(mic.isOpen, isFalse);
    speech.end(null);
    await tester.pump();
    await tester.pump();
    expect(mic.isOpen, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('finishing the session keeps its sound, and lets it be heard', (tester) async {
    session(sessionJson(mine: true, timeline: [noteEntry('tea first', minutesAgo: 5)]));
    when(() => api.liveFinishCreate(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true, live: false)));
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump();
    await hear(tester, 3);
    await tester.tap(find.text('Finish'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Finish & publish'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(mic.isOpen, isFalse);
    expect(find.text('Your sound is in the shell'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the shell is as large as the buttons above it, and says it can be stopped', (
    tester,
  ) async {
    session(sessionJson(mine: true, timeline: [noteEntry('tea first', minutesAgo: 5)]));
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    final shell = find.byType(ListeningShell);
    final above = tester.getRect(find.byTooltip('Live settings'));
    expect(tester.getSize(shell), above.size);
    expect(tester.getCenter(shell).dx, above.center.dx);
    expect(find.byIcon(Icons.stop_rounded), findsNothing);
    await shot(tester, 'shell-idle');
    await tester.tap(shell);
    await tester.pump();
    await tester.pump();
    await hear(tester, 3);
    expect(find.descendant(of: shell, matching: find.byIcon(Icons.stop_rounded)), findsOneWidget);
    const hint = 'Your sound is recorded. Tap the shell again to pause or stop.';
    expect(find.text(hint), findsOneWidget);
    await shot(tester, 'shell-records');
    await hear(tester, 4); // the words are gone
    await tester.tap(shell);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Stop'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(mic.isOpen, isFalse);
    await tester.tap(find.text('Go on recording'));
    await tester.pump();
    await hear(tester, 1);
    expect(find.text(hint), findsNothing); // they know by now
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('while live its sound is on the ruler, on a small phone with a long status', (
    tester,
  ) async {
    session(
      sessionJson(
        mine: true,
        timeline: [noteEntry('tea first', minutesAgo: 5)],
        status: 'Gluing washi and flower stickers on the page of Tuesday, with a cup of tea ' * 2,
      ),
    );
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..padding = const FakeViewPadding(top: 90, bottom: 72);
    await tester.pump();
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump();
    await hear(tester, 3);
    final ruler = tester.getRect(find.byType(LiveTimeline));
    final band = tester.getRect(find.byKey(const Key('sound-band')));
    // Above the ticks and the clock under them.
    expect(band.top, greaterThan(ruler.top));
    expect(band.bottom, lessThanOrEqualTo(ruler.bottom - 28));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('finished over a slow connection: nothing is recorded any more, and it says how far '
      'it is', (tester) async {
    session(sessionJson(mine: true, timeline: [noteEntry('tea first', minutesAgo: 5)]));
    final sending = [Completer<void>(), Completer<void>()];
    var sent = 0;
    when(
      () => api.liveUpdatesCreate(
        id: sessionId,
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {
      await sending[sent++].future;
      return LiveSessionDetail.fromJson(sessionJson(mine: true));
    });
    when(() => api.liveFinishCreate(id: sessionId))
        .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true, live: false)));
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    await tester.tap(find.byType(StageRecordButton));
    await tester.pump();
    await tester.pump();
    await hear(tester, 3);
    final app = ProviderScope.containerOf(tester.element(find.byType(LiveSessionPage)));
    for (final note in ['one', 'two']) {
      unawaited(app.read(liveOutboxProvider.notifier).add(sessionId, note: note));
    }
    await tester.pump();
    await tester.tap(find.text('Finish'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Finish & publish'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect((mic.isOpen, mic.awake), (false, false));
    expect(find.text('0 of 2 moments sent'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('Recording has stopped. It’s kept on this phone.'), findsOneWidget);
    verifyNever(() => api.liveFinishCreate(id: sessionId));
    sending[0].complete();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('1 of 2 moments sent'), findsOneWidget);
    expect(find.text('33%'), findsOneWidget);
    app.read(liveOutboxProvider.notifier).sending.value = 0.5;
    await tester.pump();
    expect(find.text('50%'), findsOneWidget);
    await shot(tester, 'finishing');
    sending[1].complete();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    verify(() => api.liveFinishCreate(id: sessionId)).called(1);
    expect(find.text('Your sound is in the shell'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what was made is played with its sound: the stage and the ruler go along', (
    tester,
  ) async {
    final start = DateTime.now().subtract(const Duration(minutes: 23));
    session(
      sessionJson(
        mine: true,
        live: false,
        timeline: [
          noteEntry('tea first', minutesAgo: 20),
          noteEntry('flowers', minutesAgo: 16),
          noteEntry('almost there', minutesAgo: 14),
        ],
      ),
    );
    store.pieces['a'] = piece('a', at: start.add(const Duration(minutes: 1)), minutes: 12);
    await pump(tester, const LiveSessionPage(sessionId: sessionId));
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'hear-closed');
    // How long it is, and with it all there is to do.
    expect(find.text('12:00'), findsOneWidget);
    await tester.tap(find.text('Recording'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Go on recording'), findsNothing);
    await shot(tester, 'hear-panel');
    await tester.tap(find.text('Watch it with the sound'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(voice.playing!.from, 0);
    expect(find.text('tea first'), findsWidgets);
    voice.at = const Duration(minutes: 6, seconds: 30).inMilliseconds;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('2 of 3'), findsOneWidget);
    expect(find.text('6:30'), findsOneWidget);
    final ruler = tester.widget<LiveTimeline>(find.byType(LiveTimeline));
    expect(ruler.at!.difference(start).inMinutes, 7);
    await shot(tester, 'hear-open');
    await tester.tap(find.byTooltip('Next step'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('3 of 3'), findsOneWidget);
    expect(voice.playing!.from, closeTo(8 * 60000, 2000));
    // Playing is in the middle, and one button beside it has every speed.
    final middle = tester.getCenter(find.byType(PlayButton)).dx;
    expect(middle, closeTo(tester.getCenter(find.byType(ReplayControls)).dx, 0.5));
    expect(find.text('4×'), findsNothing);
    expect(
      tester.getCenter(find.text('The sound as it was')).dy,
      closeTo(tester.getCenter(find.text('12:00')).dy, 3),
    );
    await tester.tap(find.byTooltip('Speed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'hear-speeds');
    await tester.tap(find.text('4×'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('No sound: too fast to hear'), findsOneWidget);
    await tester.tap(find.text('Close the sound'));
    await tester.pump(const Duration(milliseconds: 500));
    // It can be thrown away here too; what was made stays.
    await tester.tap(find.text('Recording'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shot(tester, 'hear-panel-more');
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(store.pieces, isEmpty);
    expect(find.text('Watch it with the sound'), findsNothing);
    expect(find.text('12:00'), findsNothing);
    expect(find.byType(LiveTimeline), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hundreds of recordings can be searched, by name, day and kind', (tester) async {
    final day = DateTime(2026, 12, 27, 9);
    for (var i = 0; i < 300; i++) {
      final live = i.isEven;
      store.pieces['$i'] = piece(
        '$i',
        at: day.subtract(Duration(days: i)),
        about: live ? aboutLive('s$i') : aboutPage('p$i'),
        title: live ? 'Evening $i' : 'December · Page $i',
        minutes: 1 + i % 3,
      );
    }
    await pump(tester, const SoundsPage());
    expect(find.textContaining('Recordings: 300'), findsOneWidget);
    expect(find.text('Evening 0'), findsOneWidget);
    await shot(tester, 'rec-list');
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Digital journal'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Digital journal'));
    await tester.pump();
    expect(find.textContaining('Recordings: 150'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.enterText(find.byType(TextField), 'evening 298');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Recordings: 1 '), findsOneWidget);
    // The list is much shorter now, and slides to where it begins.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(voice.playing!.id, '298');
    await shot(tester, 'rec-list-playing');
    await tester.tap(find.byTooltip('More'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.pieces.containsKey('298'), isFalse);
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
