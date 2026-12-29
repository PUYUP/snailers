import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog_core/src/features/notifications/application/push_line.dart';
import 'package:snailog_core/src/features/notifications/presentation/notification_settings_page.dart';
import 'package:snailog_core/src/features/notifications/presentation/ring_switch.dart';
import 'package:snailog_core/src/features/notifications/presentation/writing_reminder.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/shots.dart';

class _Api extends Mock implements NotificationsClient {}

/// A phone that may ring, or not.
class _Line extends Mock implements PushLine {
  bool may = true;
  int asked = 0;

  @override
  Future<void> open() async {}
  @override
  Future<bool> ask() async {
    asked++;
    return may;
  }

  @override
  Future<bool> mayRing() async => may;
}

WritingReminder _reminder({
  bool enabled = false,
  String time = '20:00',
  List<int> days = const [1, 2, 3, 4, 5, 6, 7],
  bool unlessWritten = false,
}) {
  final now = DateTime.now();
  final [hour, minute] = [for (final part in time.split(':')) int.parse(part)];
  return WritingReminder(
    enabled: enabled,
    time: time,
    days: days,
    unlessWritten: unlessWritten,
    nextAt: enabled ? DateTime(now.year, now.month, now.day + 1, hour, minute).toUtc() : null,
  );
}

void main() {
  setUpAll(() async {
    registerFallbackValue(const ChooseWritingReminderRequest(enabled: true, time: '', days: []));
    await loadLetters();
  });

  late _Api api;
  late _Line line;

  /// What the server was asked to keep, and when it answers.
  late List<ChooseWritingReminderRequest> kept;
  Completer<void>? answer;
  late bool works;

  setUp(() {
    (api, line, kept, answer, works) = (_Api(), _Line(), [], null, true);
    var mine = _reminder();
    when(api.notificationsWritingRetrieve).thenAnswer((_) async => mine);
    when(api.notificationsSettingsRetrieve).thenAnswer(
      (_) async => const NotificationSettings(
        live: true,
        discover: true,
        published: true,
        comments: true,
        reactions: true,
        followers: true,
        reminders: true,
      ),
    );
    when(() => api.notificationsWritingUpdate(body: any(named: 'body'))).thenAnswer((call) async {
      final asked = call.namedArguments[#body] as ChooseWritingReminderRequest;
      kept.add(asked);
      await answer?.future;
      if (!works) throw Exception('no line');
      return mine = _reminder(
        enabled: asked.enabled,
        time: asked.time,
        days: asked.days,
        unlessWritten: asked.unlessWritten,
      );
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('snailog/phone'),
      (call) async => call.method == 'zone' ? 'Asia/Jakarta' : null,
    );
  });

  Future<void> open(WidgetTester tester, {Widget page = const NotificationSettingsPage()}) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationsApiProvider.overrideWithValue(api),
          pushLineProvider.overrideWithValue(line),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery.withClampedTextScaling(maxScaleFactor: 1, child: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester) =>
      tester.widget<RingSwitch>(find.byKey(const Key('ring-writing'))).value;

  testWidgets('it’s turned on, with the hour and days that suit', (tester) async {
    await open(tester);
    expect(isOn(tester), isFalse);
    expect(find.byKey(const Key('writing-time')), findsNothing);

    await tester.tap(find.byKey(const Key('ring-writing')));
    await tester.pumpAndSettle();
    expect(isOn(tester), isTrue);
    expect(line.asked, 1); // whether the phone may ring
    expect(find.text('8 PM'), findsOneWidget);
    expect(find.text('Next: tomorrow, 8 PM'), findsOneWidget);
    expect(kept.single.zone, 'Asia/Jakarta');
    expect(kept.single.utcOffset, DateTime.now().timeZoneOffset.inMinutes);
    await shot(tester, 'writing-on');

    // Not on Sundays.
    await tester.tap(find.byKey(const Key('writing-day-7')));
    await tester.pumpAndSettle();
    expect(kept.last.days, [1, 2, 3, 4, 5, 6]);
    expect(kept.last.time, '20:00');

    // Always, unless they'd rather not once they've written.
    expect(kept.last.unlessWritten, isFalse);
    await tester.tap(find.text('Not on a day I already wrote'));
    await tester.pumpAndSettle();
    expect(kept.last.unlessWritten, isTrue);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await shot(tester, 'writing-unless');

    await tester.tap(find.byKey(const Key('writing-time')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AM'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(kept.last.time, '08:00');
    expect(find.text('8 AM'), findsOneWidget);
  });

  testWidgets('one day always stays', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('ring-writing')));
    await tester.pumpAndSettle();
    for (var day = 1; day <= 7; day++) {
      await tester.tap(find.byKey(Key('writing-day-$day')));
      await tester.pumpAndSettle();
    }
    expect(kept.last.days, [7]);
    expect(kept, hasLength(7));
  });

  Widget page(void Function(BuildContext context) open) => Scaffold(
    body: Builder(
      builder: (context) => TextButton(onPressed: () => open(context), child: const Text('open')),
    ),
  );

  testWidgets('what was chosen last counts, however slow the server is', (tester) async {
    await open(
      tester,
      page: page(
        (context) => unawaited(
          Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const NotificationSettingsPage()),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    answer = Completer();
    await tester.tap(find.byKey(const Key('ring-writing')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (final day in [1, 2, 3]) {
      await tester.tap(find.byKey(Key('writing-day-$day')));
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Left before it answers.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(kept, hasLength(1));
    answer!.complete();
    await tester.pumpAndSettle();
    expect(kept, hasLength(2)); // not each in between
    expect(kept.last.days, [4, 5, 6, 7]);
  });

  testWidgets('back as it was when it can’t be kept', (tester) async {
    await open(tester);
    works = false;
    await tester.tap(find.byKey(const Key('ring-writing')));
    await tester.pumpAndSettle();
    expect(isOn(tester), isFalse);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a phone that may not ring is said', (tester) async {
    line.may = false;
    final opened = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('snailog/phone'),
      (call) async {
        opened.add(call.method);
        return null;
      },
    );
    await open(tester);
    await shot(tester, 'writing-silent');
    await tester.tap(find.text('Open the phone’s settings'));
    expect(opened, ['notifications']);

    // Turned on there, and back.
    line.may = true;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.text('Open the phone’s settings'), findsNothing);
  });

  testWidgets('it’s near the journals as well', (tester) async {
    await open(tester, page: page(WritingReminderChoice.open));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ring-writing')));
    await tester.pumpAndSettle();
    expect(find.text('Next: tomorrow, 8 PM'), findsOneWidget);
    await shot(tester, 'writing-sheet');
  });

  test('without the channel the phone says nothing', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('snailog/phone'),
      null,
    );
    expect(await const Phone().zone(), '');
  });
}
