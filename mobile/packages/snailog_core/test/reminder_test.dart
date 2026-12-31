import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart' hide Used;
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/canvas/journal_paper.dart' show journalPeekProvider;
import 'package:snailog_core/src/features/canvas/shelf.dart' show BookSize;
import 'package:snailog_core/src/features/canvas/used.dart' show JournalSum;
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart'
    show myProfileProvider;
import 'package:snailog_core/src/features/home/home_order.dart' show hasDigitalProvider;
import 'package:snailog_core/src/features/home/home_providers.dart';
import 'package:snailog_core/src/features/home/masthead.dart';
import 'package:snailog_core/src/features/home/reminder.dart';
import 'package:snailog_core/src/features/stats/month_page.dart';
import 'package:snailog_core/src/features/stats/recaps.dart';
import 'package:snailog_core/src/features/stats/recaps_page.dart';
import 'package:snailog_core/src/features/stats/stats_providers.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'home_test.dart' show homePeek;
import 'stats_test.dart' show nothing, statsJson;
import 'support/fake_collection.dart';
import 'support/hobbies.dart';
import 'support/shots.dart';

JournalSum _pages(List<DateTime> days) => JournalSum(
  pages: days.length,
  used: const [],
  colours: const [],
  months: [
    if (days.isNotEmpty) (year: days.first.year, month: days.first.month, pages: days.length),
  ],
  begun: [for (final day in days) (page: '$day', size: BookSize.a5, at: day)],
);

void main() {
  tearDown(() => appLanguage = AppLanguage.english);

  test('the last three days of a month and the first five after it', () {
    expect(reminderOn(DateTime(2027, 1, 28)), isNull);
    expect(reminderOn(DateTime(2027, 1, 29))!.text, 'Two days left in January');
    expect(reminderOn(DateTime(2027, 1, 30))!.text, 'One day left in January');
    expect(reminderOn(DateTime(2027, 1, 31))!.text, 'Last day of January!');
    expect(reminderOn(DateTime(2027, 2, 1))!.text, 'Your January is ready!');
    expect(reminderOn(DateTime(2027, 2, 5))!.text, 'Your January is ready!');
    expect(reminderOn(DateTime(2027, 2, 6)), isNull);
    // February is shorter, and in 2028 a day longer.
    expect(reminderOn(DateTime(2027, 2, 26))!.left, 2);
    expect(reminderOn(DateTime(2028, 2, 26)), isNull);
    expect(reminderOn(DateTime(2028, 2, 29))!.left, 0);

    // Each message is one of its own, the same on all of its days.
    String id(int month, int day) => reminderOn(DateTime(2027, month, day))!.id;
    expect(id(1, 29), id(1, 31));
    expect(id(2, 1), id(2, 5));
    expect({id(1, 31), id(2, 1), id(2, 28), id(3, 1)}, hasLength(4));
    expect(reminderOn(DateTime(2027, 2, 3))!.route, '/stats/month/2027/1');
    expect(reminderOn(DateTime(2027, 2, 3))!.leaf, ('FEB', '3'));
    expect(reminderOn(DateTime(2027, 2, 3))!.before, ('JAN', '31'));
  });

  test('around New Year only the year, until January 10', () {
    expect(reminderOn(DateTime(2026, 12, 28)), isNull);
    expect(reminderOn(DateTime(2026, 12, 31))!.text, 'Last day of 2026!');
    final done = reminderOn(DateTime(2027, 1, 1))!;
    expect((done.text, done.route), ('Your 2026 is ready!', '/stats/year/2026'));
    expect((done.before, done.leaf), (('DEC', '2026'), ('JAN', '2027')));
    expect(reminderOn(DateTime(2027, 1, 10))!.id, done.id);
    expect(reminderOn(DateTime(2027, 1, 11)), isNull);
  });

  test('one line about the days', () {
    Set<DateTime> on(List<int> days) => {for (final day in days) DateTime(2027, 1, day)};
    expect(monthInWords(on([5, 6])), isNull);
    // 2, 3, 9 and 10 are weekends.
    expect(monthInWords(on([2, 3, 9, 10, 13, 20])), 'Most of it on weekends: 4 of 6 days.');
    expect(monthInWords(on([4, 5, 6, 7, 13, 21])), '4 days in a row, your best run.');
    expect(monthInWords(on([5, 12, 19, 21])), 'Most of it on Tuesday: 3 of 4 days.');
    expect(monthInWords(on([5, 14, 27])), isNull);
  });

  late SharedPreferences kept;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    kept = await SharedPreferences.getInstance();
  });

  final month = statsJson({
    'creations': 6,
    'active_days': 14,
    'days': [
      for (final day in [1, 2, 3, 5, 8, 9, 10, 12, 15, 16, 17, 20, 22, 23])
        {'date': '2027-01-${'$day'.padLeft(2, '0')}', 'count': 1},
    ],
  });

  Future<List<StatsRange>> pump(
    WidgetTester tester,
    DateTime today, {
    Size size = const Size(360, 780),
    Map<String, Object?>? json,
    JournalSum? digital,
    int creations = 3,
    String at = '/',
    bool still = false,
    ThemeData? theme,
    bool here = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <StatsRange>[];
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          todayProvider.overrideWithValue(today),
          preferencesProvider.overrideWithValue(kept),
          hasDigitalProvider.overrideWithValue(digital != null),
          journalPeekProvider.overrideWith((_) async => const []),
          homeProvider.overrideWith((_) async => homePeek(creations: creations)),
          statsProvider.overrideWith((ref, range) async {
            asked.add(range);
            return Stats.fromJson(json ?? month);
          }),
          if (here) statsHereProvider.overrideWith((_, _) async => Stats.fromJson(json ?? month)),
          journalSumProvider.overrideWith((_, _) async => digital),
          collectionApiProvider.overrideWithValue(emptyCollection()),
          myProfileProvider.overrideWith(
            (ref) async => const Profile(
              handle: 'ana',
              name: 'Ana',
              bio: '',
              avatar: null,
              whoComments: WhoCommentsEnum.everyone,
              webPage: false,
              webUrl: null,
            ),
          ),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: theme ?? AppTheme.light(),
          routerConfig: GoRouter(
            initialLocation: at,
            routes: [
              GoRoute(
                path: '/',
                builder: (context, _) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(disableAnimations: still),
                  child: Scaffold(
                    appBar: PreferredSize(
                      preferredSize: const Size.fromHeight(84),
                      child: SafeArea(
                        bottom: false,
                        child: Masthead(name: 'snailog journal', onOpen: (to) => context.push(to)),
                      ),
                    ),
                  ),
                ),
              ),
              GoRoute(path: Routes.recaps, builder: (_, _) => const RecapsPage()),
              GoRoute(
                path: '/stats/month/:year/:month',
                builder: (_, state) => MonthPage(
                  year: int.parse(state.pathParameters['year']!),
                  month: int.parse(state.pathParameters['month']!),
                ),
              ),
              GoRoute(path: '/stats/year/:year', builder: (_, _) => const Text('the year')),
            ],
          ),
        ),
      ),
    );
    return asked;
  }

  final dot = find.byWidgetPredicate(
    (one) => one is Container && (one.decoration as BoxDecoration?)?.shape == BoxShape.circle,
  );

  testWidgets('the snail is alone on an ordinary day', (tester) async {
    final asked = await pump(tester, DateTime(2027, 1, 20));
    await tester.pumpAndSettle();
    expect(find.text('JAN'), findsNothing);
    expect(dot, findsNothing);
    expect(asked, isEmpty); // nothing is asked for it
  });

  testWidgets('what this phone knows is enough: the server isn’t asked for it', (tester) async {
    final asked = await pump(tester, DateTime(2027, 2, 1), here: true);
    await tester.pumpAndSettle();
    expect(find.text('Your January is ready!'), findsOneWidget);
    expect(asked, isEmpty);
  });

  testWidgets('the balloon stays until it is tapped, then there is a dot', (tester) async {
    final asked = await pump(tester, DateTime(2027, 2, 1));
    await tester.pumpAndSettle();
    expect(asked.toSet(), {monthRange(2027, 1)});
    expect(find.text('Your January is ready!'), findsOneWidget);
    expect(find.text('FEB'), findsOneWidget);
    expect(find.text('JAN'), findsNothing);
    expect(dot, findsNothing);

    // Opened again two days later: it still says so.
    await pump(tester, DateTime(2027, 2, 3));
    await tester.pumpAndSettle();
    expect(find.text('Your January is ready!'), findsOneWidget);

    await tester.tap(find.text('Your January is ready!'));
    await tester.pumpAndSettle();
    expect(find.text('January 2027'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Your January is ready!'), findsNothing);
    expect(dot, findsOneWidget);

    // Not again, but the calendar still opens it.
    await pump(tester, DateTime(2027, 2, 5));
    await tester.pumpAndSettle();
    expect(find.text('Your January is ready!'), findsNothing);
    expect(dot, findsOneWidget);
    await tester.tap(find.text('FEB'));
    await tester.pumpAndSettle();
    expect(find.text('January 2027'), findsOneWidget);

    await pump(tester, DateTime(2027, 2, 6));
    await tester.pumpAndSettle();
    expect(find.text('FEB'), findsNothing);
    expect(dot, findsNothing);

    // The next message is another one.
    await pump(tester, DateTime(2027, 2, 27));
    await tester.pumpAndSettle();
    expect(find.text('One day left in February'), findsOneWidget);
    expect(dot, findsNothing);
  });

  testWidgets('the calendar is as good as the balloon', (tester) async {
    await pump(tester, DateTime(2027, 1, 1));
    await tester.pumpAndSettle();
    expect(find.text('Your 2026 is ready!'), findsOneWidget);
    expect(find.text('2027'), findsOneWidget);
    await tester.tap(find.text('2027'));
    await tester.pumpAndSettle();
    expect(find.text('the year'), findsOneWidget);
    expect(kept.getString('recap_seen'), 'done-2026');
  });

  testWidgets('nothing to look back on, nothing to say', (tester) async {
    await pump(tester, DateTime(2027, 2, 1), json: nothing);
    await tester.pumpAndSettle();
    expect(find.text('FEB'), findsNothing);
    // Who has only just come isn't told that the month is over.
    await pump(tester, DateTime(2027, 1, 30), creations: 0);
    await tester.pumpAndSettle();
    expect(find.text('JAN'), findsNothing);
    await pump(tester, DateTime(2027, 1, 30));
    await tester.pumpAndSettle();
    expect(find.text('JAN'), findsOneWidget);
    // Only digital pages are enough.
    await pump(
      tester,
      DateTime(2027, 2, 1),
      json: nothing,
      digital: _pages([DateTime(2027, 1, 4)]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your January is ready!'), findsOneWidget);
  });

  testWidgets('without animations it is all there at once', (tester) async {
    await pump(tester, DateTime(2027, 1, 1), still: true);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('Your 2026 is ready!'), findsOneWidget);
    expect(find.text('DEC'), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('it plays once and then nothing moves', (tester) async {
    await loadLetters();
    for (final (name, day) in [
      ('ending', DateTime(2027, 1, 29)),
      ('done', DateTime(2027, 2, 1)),
      ('year', DateTime(2027, 1, 1)),
    ]) {
      await pump(tester, day);
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      var at = 0;
      for (final ms in [900, 1900, 2850, 3050, 3300, 3800, 5000]) {
        await tester.pump(Duration(milliseconds: ms - at));
        at = ms;
        await shot(tester, 'snail-$name-$ms');
      }
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 12),
      );
      await shot(tester, 'snail-$name-end');
    }
  });

  testWidgets('what it says fits in every language, with large letters too', (tester) async {
    await loadLetters();
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final language in AppLanguage.values) {
      appLanguage = language;
      for (final (size, scale) in [(const Size(360, 120), 1.0), (const Size(320, 120), 1.6)]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        // September is the longest.
        await pump(tester, DateTime(2027, 9, 28), size: size, still: true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$language $scale');
        await shot(tester, 'snail-${language.code}-$scale');
        final say = find.text(reminderOn(DateTime(2027, 9, 28))!.text);
        expect(say, findsOneWidget);
        final (box, snail) = (tester.getRect(say), tester.getRect(find.text('28')));
        expect(box.right, lessThan(snail.left - 50));
        expect(box.left, greaterThan(24));
      }
    }
  });

  testWidgets('a month on one page', (tester) async {
    await loadLetters();
    final digital = _pages([
      for (final day in [31, 28, 27, 24]) DateTime(2027, 1, day),
    ]);
    for (final language in [AppLanguage.english, AppLanguage.indonesian, AppLanguage.german]) {
      appLanguage = language;
      await pump(
        tester,
        DateTime(2027, 2, 1),
        at: Routes.month(2027, 1),
        digital: digital,
        size: const Size(360, 780),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Both together: 14 days on paper, 4 more in the digital journals.
      expect(find.text('18'), findsNWidgets(2)); // the day as well
      await shot(tester, 'month-${language.code}');
    }
    appLanguage = AppLanguage.english;
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('Washi'), findsOneWidget); // the looks to share it in
    await shot(tester, 'month-share');
  });

  testWidgets('a month with nothing in it says so', (tester) async {
    await pump(tester, DateTime(2027, 3, 1), at: Routes.month(2027, 2), json: nothing);
    await tester.pumpAndSettle();
    expect(find.text('A quiet month'), findsOneWidget);
    await pump(tester, DateTime(2027, 2, 27), at: Routes.month(2027, 2), json: nothing);
    await tester.pumpAndSettle();
    expect(find.text('Still empty'), findsOneWidget);
  });

  testWidgets('every month and year can be found', (tester) async {
    await loadLetters();
    await pump(
      tester,
      DateTime(2027, 2, 14),
      at: Routes.recaps,
      size: const Size(360, 1000),
      json: {...month, 'start': '2026-11-03'},
    );
    await tester.pumpAndSettle();
    expect(find.text('Your 2027'), findsOneWidget);
    expect(find.text('14'), findsOneWidget); // days in January
    await shot(tester, 'recaps');
    // What's still to come can't be opened.
    await tester.tap(find.text('Mar'));
    await tester.pumpAndSettle();
    expect(find.text('Your 2027'), findsOneWidget);
    expect(tester.widget<IconButton>(find.byType(IconButton).last).onPressed, isNull);

    await tester.tap(find.byTooltip('Year before'));
    await tester.pumpAndSettle();
    expect(find.text('Your 2026'), findsOneWidget);
    await tester.tap(find.text('Oct')); // before it all began
    await tester.pumpAndSettle();
    expect(find.text('Your 2026'), findsOneWidget);
    await tester.tap(find.text('Nov'));
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);
  });

  testWidgets('the list fits a narrow phone with large letters, in the dark', (tester) async {
    await loadLetters();
    appLanguage = AppLanguage.german;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(
      tester,
      DateTime(2027, 2, 14),
      at: Routes.recaps,
      size: const Size(320, 1200),
      theme: AppTheme.dark(),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await shot(tester, 'recaps-dark');
    await pump(tester, DateTime(2027, 2, 1), still: true, theme: AppTheme.dark());
    await tester.pumpAndSettle();
    await shot(tester, 'snail-dark');
  });
}
