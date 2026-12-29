import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/features/sound/record_button.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_recorder.dart';
import 'package:snailog_core/src/features/sound/sound_saved_page.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds_page.dart';
import 'package:snailog_core/src/features/sound/two/arrivals.dart';
import 'package:snailog_core/src/features/sound/two/room_log.dart';
import 'package:snailog_core/src/features/sound/two/second_phone.dart';
import 'package:snailog_core/src/features/sound/two/second_phone_page.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_sound.dart';
import 'support/shots.dart';
import 'support/two_phones.dart';

void main() {
  setUpAll(loadLetters);

  late Hub hub;
  late Phone main, second;
  setUp(() {
    Phone.passed = Duration.zero;
    hub = Hub();
    (main, second) = (
      Phone(hub, 'main', MemorySoundStore()),
      Phone(hub, 'second', MemorySoundStore()),
    );
  });

  void screen(WidgetTester tester, {Size size = const Size(360, 800), double letters = 1}) {
    tester.view
      ..physicalSize = size * 3
      ..devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = letters;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
  }

  Future<void> show(WidgetTester tester, Phone phone, Widget home) => tester.pumpWidget(
    UncontrolledProviderScope(
      key: ValueKey(phone.id),
      container: phone.app,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: AppTheme.light(), home: home),
    ),
  );

  /// Time goes by, on both.
  Future<void> go(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      Phone.passed += const Duration(milliseconds: 100);
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> over(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    main.app.dispose();
    second.app.dispose();
    await go(tester, 3);
  }

  final live = (kind: SoundKind.live, id: '018f0000-0000-7000-8000-000000000001');

  testWidgets('from the panel another phone is asked to listen', (tester) async {
    screen(tester);
    await show(
      tester,
      main,
      Scaffold(
        body: Center(
          child: StageRecordButton(about: live, title: 'Sunday, rain'),
        ),
      ),
    );
    await tester.tap(find.byType(StageRecordButton));
    await go(tester, 3);
    expect(main.mic.isOpen, isTrue);
    await tester.tap(find.byType(StageRecordButton));
    await go(tester, 5);
    await tester.tap(find.text('Use 2 phones'));
    await go(tester, 5);
    await shot(tester, 'two-choose');
    await tester.tap(find.text('A second phone'));
    await go(tester);
    expect(main.mic.isOpen, isFalse);
    expect(find.text('Waiting for the second phone…'), findsOneWidget);
    expect(find.text('Use this phone'), findsOneWidget);
    await shot(tester, 'two-asking');

    final phone = second.app.read(secondPhoneProvider.notifier);
    phone.look().ignore();
    await go(tester);
    phone.join().ignore();
    await go(tester, 25);
    second.mic.hear(adts(60));
    await go(tester, 25);
    expect(find.text('The second phone listens · battery 82%'), findsOneWidget);
    expect(find.text('Whoever watches live doesn’t hear this'), findsOneWidget);
    await shot(tester, 'two-listens');

    hub.cut('second');
    await go(tester, 3);
    expect(find.textContaining('It goes on by itself'), findsOneWidget);
    await shot(tester, 'two-silent');
    hub.offline.clear();
    await go(tester, 40);
    expect(find.text('The second phone listens · battery 82%'), findsOneWidget);

    // Stopped over there, the panel says where it is now.
    phone.stop().ignore();
    await go(tester, 12);
    expect(find.text('The second phone listens · battery 82%'), findsNothing);
    expect(find.text('Your sound comes here from the second phone by itself.'), findsOneWidget);
    expect(find.text('Recorded so far'), findsOneWidget);
    expect(find.text('0:00'), findsNothing);
    await shot(tester, 'two-comes');
    await tester.tap(find.byTooltip('Close'));
    await go(tester, 5);
    expect(find.text('Record'), findsNothing);
    await shot(tester, 'two-comes-shell');
    expect(main.app.read(soundRecorderProvider).on, isFalse);
    await over(tester);
  });

  testWidgets('the second phone asks, listens in the dark, and says when it’s across', (
    tester,
  ) async {
    screen(tester);
    main.app.read(soundRecorderProvider.notifier).useOther(live, title: 'Sunday, rain').ignore();
    await show(tester, second, const SecondPhonePage());
    await go(tester);
    second.app.read(secondPhoneProvider.notifier).look().ignore();
    await go(tester);
    expect(find.text('Use this phone as the microphone?'), findsOneWidget);
    expect(find.text('Sunday, rain'), findsOneWidget);
    await shot(tester, 'two-asks');
    await tester.tap(find.text('Yes, record from here'));
    await go(tester, 20);
    second.mic.hear(adts(120));
    await go(tester, 20);
    expect(find.text('Connected to the main phone'), findsOneWidget);
    await shot(tester, 'two-dark');
    hub.cut('second');
    await go(tester, 2);
    expect(find.text('No connection to the main phone right now'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await go(tester, 5);
    expect(find.text('Recording is paused'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await go(tester, 5);
    // The file of it isn't really there: that's found out outside of the time of a test.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await go(tester, 5);
    expect(find.text('It’s sent once there’s internet'), findsOneWidget);
    expect(find.text('Try now'), findsOneWidget);
    await shot(tester, 'two-over');
    await over(tester);
  });

  testWidgets('what’s still to come is in sight, and can be let go', (tester) async {
    screen(tester);
    final log = RoomLog(id: 'r', joined: true)
      ..begin(live, 'Sunday, rain', 0)
      ..end(60000);
    main.app.read(arrivalsProvider.notifier).add(log).ignore();
    await show(tester, main, SoundComingPage(live));
    await go(tester);
    expect(find.text('Your sound is on its way from the second phone'), findsOneWidget);
    await shot(tester, 'two-coming');
    await show(tester, main, const SoundsPage());
    await go(tester);
    expect(find.textContaining('Comes from the second phone'), findsOneWidget);
    expect(find.text('Nothing matches'), findsNothing);
    await shot(tester, 'two-list');
    await tester.tap(find.byTooltip('Don’t wait for it'));
    await go(tester);
    expect(find.textContaining('Comes from the second phone'), findsNothing);
    expect(main.app.read(arrivalsProvider), isEmpty);
    await over(tester);
  });

  testWidgets('it fits in every language, on a small phone with large letters', (tester) async {
    screen(tester, size: const Size(320, 568), letters: 1.4);
    addTearDown(() => appLanguage = AppLanguage.english);
    main.app.read(soundRecorderProvider.notifier).useOther(live, title: 'Sunday, rain').ignore();
    await go(tester);
    second.app.read(secondPhoneProvider.notifier).look().ignore();
    await go(tester);
    for (final language in AppLanguage.values) {
      appLanguage = language;
      await tester.pumpWidget(const SizedBox());
      await show(tester, second, const SecondPhonePage());
      await go(tester, 2);
      expect(tester.takeException(), isNull, reason: language.code);
    }
    await over(tester);
  });
}
