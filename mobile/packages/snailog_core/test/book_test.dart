import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:share_plus/share_plus.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/book/book_choice.dart';
import 'package:snailog_core/src/features/canvas/colour_sheet.dart';
import 'package:snailog_core/src/features/book/book_file.dart';
import 'package:snailog_core/src/features/book/book_maker.dart';
import 'package:snailog_core/src/features/book/book_page.dart';
import 'package:snailog_core/src/features/book/book_pages.dart';
import 'package:snailog_core/src/features/book/look_inside_page.dart';
import 'package:snailog_core/src/features/book/pdf.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart'
    show myProfileProvider;
import 'package:snailog_core/src/features/modules/hobbies.dart' show hobbyProvider;
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/features/stats/stats_providers.dart' show statsApiProvider;
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/hobbies.dart';

BookCreation made(
  String name, {
  int month = 12,
  String story = '',
  bool private = false,
  int moments = 0,
  int minutes = 0,
  List<(String, String, int?)> uses = const [],
}) => BookCreation(
  id: name,
  name: name,
  description: story,
  pack: 'christmas',
  private: private,
  publishedAt: DateTime(2026, month, 20, 12),
  minutes: minutes,
  photos: const [],
  madeWith: [
    for (final (name, kind, quantity) in uses)
      BookUse(
        item: ItemRef.fromJson({
          'id': name,
          'name': name,
          'kind': kind,
          'unit': '',
          'thumbnail': null,
        }),
        quantity: quantity,
      ),
  ],
  madeLive: moments > 0,
  moments: [
    for (var i = 1; i <= moments; i++)
      BookMoment(
        at: DateTime(2026, month, 20, 9, i % 60),
        note: 'moment $i',
        image: null,
        thumbnail: null,
      ),
  ],
);

const BookSpan december = (year: 2026, month: 12);
const BookSpan wholeYear = (year: 2026, month: null);

class _Stats extends Mock implements StatsClient {}

class _Kept implements BookFile {
  final bytes = BytesBuilder();
  bool discarded = false;

  @override
  void add(Uint8List more) => bytes.add(more);
  @override
  Future<void> settle() async {}
  @override
  Future<XFile> finish() async => XFile.fromData(bytes.toBytes(), name: 'book.pdf');
  @override
  Future<void> discard() async => discarded = true;
}

void main() {
  test('a year with hundreds of creations comes in parts', () async {
    final api = _Stats();
    final all = [for (var i = 0; i < 230; i++) made('Page $i')];
    final asked = <int>[];
    when(
      () => api.statsBookList(
        module: any(named: 'module'),
        start: any(named: 'start'),
        end: any(named: 'end'),
        utcOffset: any(named: 'utcOffset'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
      ),
    ).thenAnswer((call) async {
      final from = call.namedArguments[#offset] as int;
      asked.add(from);
      return [...all.skip(from).take(call.namedArguments[#limit] as int)];
    });
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        statsApiProvider.overrideWithValue(api),
        hobbyProvider.overrideWithValue(journalApp),
      ],
    );
    addTearDown(container.dispose);
    final found = container.listen(bookProvider(wholeYear), (_, _) {});
    expect(
      [for (final one in await container.read(bookProvider(wholeYear).future)) one.name],
      [for (final one in all) one.name],
    );
    expect(asked, [0, 40, 80, 120, 160, 200]);
    found.close();
  });

  /// All the words of each page.
  Future<List<String>> read(
    WidgetTester tester,
    List<BookCreation> creations, {
    BookSpan span = december,
    BookChoices choices = const BookChoices(),
  }) async {
    late List<BookLeaf> leaves;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) {
            leaves = layBook(
              context,
              span: span,
              creations: creations,
              choices: choices,
              maker: 'Nala',
            );
            return const SizedBox();
          },
        ),
      ),
    );
    final pages = <String>[];
    for (final leaf in leaves) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Center(child: BookPageView(leaf)),
        ),
      );
      expect(tester.takeException(), isNull);
      pages.add(
        [
          for (final text in tester.widgetList<RichText>(find.byType(RichText)))
            text.text.toPlainText(),
        ].join('\n'),
      );
    }
    return pages;
  }

  testWidgets('a month: cover, all of it at a glance, numbers, each creation, back', (
    tester,
  ) async {
    final pages = await read(tester, [
      made(
        'Neighbor cards',
        story: 'Glue on everything.',
        minutes: 90,
        uses: [('Fern', 'consumable', 6), ('Pen', 'durable', null)],
      ),
      made('Sunday page', minutes: 30, uses: [('Fern', 'consumable', 2)]),
    ]);
    expect(pages.first, allOf(contains('December'), contains('2026, by Nala')));
    expect(pages[1], contains('2 creations'));
    expect(
      pages[2],
      allOf(contains('my month'), contains('2 h'), contains('8'), contains('Used most: Fern, Pen')),
    );
    expect(pages[2], isNot(contains('made live')));
    expect(
      pages[3],
      allOf(contains('Neighbor cards'), contains('Glue on'), contains('December 20')),
    );
    expect(pages[4], allOf(contains('made with'), contains('6×'), contains('With Pen')));
    expect(pages[5], contains('Sunday page'));
    expect(pages[6], contains('made with'));
    // One more, so the back is the outside of a sheet.
    expect(pages.last, contains('made slowly, by Nala'));
    expect(pages, hasLength(8));
  });

  testWidgets('what is turned off is not in it', (tester) async {
    final pages = await read(tester, [
      made('Page', story: 'A secret.', moments: 2, uses: [('Fern', 'consumable', 6)]),
    ], choices: const BookChoices(stories: false, madeWith: false, live: false, numbers: false));
    final all = pages.join('\n');
    for (final word in ['secret', 'made with', 'how it came', 'my month', 'moment']) {
      expect(all, isNot(contains(word)));
    }
    expect(all, contains('Page'));
  });

  testWidgets('a long story goes on, and not a word is lost', (tester) async {
    final story = [for (var i = 0; i < 900; i++) 'word$i'].join(' ');
    final pages = await read(tester, [made('Long', story: story)]);
    final words = RegExp(r'word\d+').allMatches(pages.join('\n')).map((m) => m[0]).toList();
    expect(words, [for (var i = 0; i < 900; i++) 'word$i']);
    expect(pages.where((page) => page.contains('word')).length, greaterThan(2));
  });

  testWidgets('a live one comes together moment by moment; a very long one says so', (
    tester,
  ) async {
    var pages = await read(tester, [made('Short', moments: 3, minutes: 72)]);
    expect(pages[3], allOf(contains('how it came together'), contains('moment 1\n')));
    expect(pages[3], contains('9:03 AM\nmoment 3'));
    expect(pages[4], contains('Made live in 1 h 12 m'));

    pages = await read(tester, [made('Long', moments: 120)]);
    final live = pages.where((page) => page.contains('moment ')).toList();
    expect(live, hasLength(4));
    expect(live.first, contains('moment 1\n'));
    expect(live.last, allOf(contains('moment 120'), contains('16 of 120 moments')));
  });

  testWidgets('a year says on which page each month begins', (tester) async {
    final pages = await read(tester, [
      made('One', month: 3),
      made('Two', month: 3),
      made('Three', month: 11),
    ], span: wholeYear);
    expect(pages.first, allOf(contains('My 2026'), contains('by Nala')));
    expect(pages[1], allOf(contains('March\n2 creations\n4'), contains('November\n1 creation\n7')));
    expect(pages[2], contains('my year'));
    expect(pages[3], contains('March'));
    expect(pages[6], contains('November'));
  });

  test('a PDF says where everything in it is', () {
    final out = BytesBuilder();
    PicturePdf(out.add, title: 'Désember')
      ..addPage(Uint8List.fromList([1, 2, 3]), pixelWidth: 10, pixelHeight: 20)
      ..addPage(Uint8List.fromList([4, 5]), pixelWidth: 10, pixelHeight: 20)
      ..finish();
    final bytes = out.toBytes();
    final text = latin1.decode(bytes);
    expect(text, startsWith('%PDF-1.4'));
    expect(text, contains('/Count 2 /Kids [6 0 R 9 0 R]'));
    final table = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(text)![1]!);
    expect(text.substring(table), startsWith('xref\n0 10\n'));
    final starts = RegExp(r'(\d{10}) 00000 n ').allMatches(text).map((m) => int.parse(m[1]!));
    for (final (index, start) in starts.indexed) {
      expect(text.substring(start), startsWith('${index + 1} 0 obj'));
    }
    expect(starts, hasLength(9));
  });

  group('the page', () {
    late List<(XFile, String)> shared;
    late _Kept file;

    SharedPreferences? kept;

    Future<void> pump(
      WidgetTester tester, {
      List<BookCreation> creations = const [],
      bool everything = true,
      Size size = const Size(402, 874),
      double text = 1,
      bool dark = false,
      String? month,
    }) async {
      shared = [];
      file = _Kept();
      tester.view
        ..physicalSize = size * 3
        ..devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            latestMonthProvider.overrideWith((ref) async => december),
            madeInMonthsProvider.overrideWith(
              (ref, year) async => [
                for (var month = 1; month <= 12; month++) year == 2026 && month > 10 ? 2 : 0,
              ],
            ),
            bookClockProvider.overrideWithValue(() => DateTime(2026, 12, 26)),
            bookProvider.overrideWith((ref, span) async => creations),
            hasEverythingProvider.overrideWithValue(everything),
            preferencesProvider.overrideWithValue(kept),
            myProfileProvider.overrideWith(
              (ref) async => const Profile(
                handle: 'nala',
                name: 'Nala',
                bio: '',
                avatar: null,
                whoComments: WhoCommentsEnum.everyone,
                webPage: false,
                webUrl: null,
              ),
            ),
            openBookFileProvider.overrideWithValue((_) async => file),
            shareBookProvider.overrideWithValue((book, name, _) async => shared.add((book, name))),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            routerConfig: GoRouter(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) => BookPage(month: month),
                ),
                GoRoute(path: '/pro', builder: (_, _) => const Text('PRO PAGE')),
                GoRoute(path: '/profile/pro', builder: (_, _) => const Text('PRO PAGE')),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a reminder opens it at its month', (tester) async {
      await pump(tester, creations: [made('Card', month: 11)], month: '2026-11');
      expect(find.widgetWithText(ChoiceChip, 'November'), findsOneWidget);
      expect(
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'November')).selected,
        isTrue,
      );
      expect(find.widgetWithText(ChoiceChip, 'December'), findsNothing);
      // What isn't a month is the last one with something in it.
      for (final odd in ['2026-13', '2026', 'x-1', '']) {
        expect(BookSpanDays.ofMonth(odd), isNull, reason: odd);
      }
    });

    testWidgets('looks inside, and makes a PDF of every page', (tester) async {
      await pump(
        tester,
        creations: [
          made('Card', uses: [('Fern', 'consumable', 6)]),
        ],
      );
      await tester.tap(find.text('Look inside'));
      await tester.pumpAndSettle();
      expect(find.text('6 pages, A5, ready to print'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Download PDF'));
        for (var i = 0; i < 400 && shared.isEmpty; i++) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
      });
      await tester.pumpAndSettle();
      final (_, name) = shared.single;
      expect(name, 'snailog-December-2026.pdf');
      final text = latin1.decode(file.bytes.toBytes());
      expect(text, contains('/Count 6 '));
      expect(text, contains('/Width 1500 /Height 2130'));
      expect(file.discarded, isFalse);
      if (Platform.environment['BOOK_OUT'] case final path?) {
        File(path).writeAsBytesSync(file.bytes.toBytes());
      }
      // A second time it's there already.
      await tester.tap(find.text('Download PDF'));
      await tester.pumpAndSettle();
      expect(shared, hasLength(2));
    });

    testWidgets('looking is free, the PDF comes with PRO', (tester) async {
      await pump(tester, creations: [made('Card')], everything: false);
      await tester.tap(find.text('Look inside'));
      await tester.pumpAndSettle();
      expect(find.byType(LookInsidePage), findsOneWidget);
      expect(find.text('PRO'), findsOneWidget);
      await tester.tap(find.text('Download PDF'));
      await tester.pumpAndSettle();
      expect(find.text('PRO PAGE'), findsOneWidget);
      expect(shared, isEmpty);
    });

    testWidgets('the cover has any colour, and keeps it', (tester) async {
      SharedPreferences.setMockInitialValues({});
      kept = await SharedPreferences.getInstance();
      addTearDown(() => kept = null);
      addTearDown(() => ownColours.value = const []);
      BookLeaf cover() => tester.widget<ClosedBook>(find.byType(ClosedBook)).leaf;
      Color? title() => tester.widget<Text>(find.text('December').first).style?.color;
      await pump(tester, creations: [made('Card')]);
      expect(cover().paper, bookCoverColours.first);
      expect(title(), AppTheme.ink);
      await tester.tap(find.bySemanticsLabel('Mix a colour'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '101840');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this colour'));
      await tester.pumpAndSettle();
      expect(cover().paper, const Color(0xFF101840));
      expect(title(), isNot(AppTheme.ink)); // light on dark
      await tester.pumpWidget(const SizedBox());
      await pump(tester, creations: [made('Card')]);
      expect(cover().paper, const Color(0xFF101840));
      if (const String.fromEnvironment('SHOTS') case final where when where.isNotEmpty) {
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('$where/cover.png'));
      }
    });

    testWidgets('private ones can be left out', (tester) async {
      await pump(tester, creations: [made('Mine', private: true)]);
      await tester.scrollUntilVisible(
        find.text('Private creations'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Private creations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Private creations'));
      await tester.pumpAndSettle();
      expect(find.text('All of December 2026 is private.'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Look inside')).onPressed,
        isNull,
      );
    });

    testWidgets('all of the year right away, without having picked a month', (tester) async {
      await pump(tester, creations: [made('Card')]);
      await tester.tap(find.widgetWithText(ChoiceChip, 'All of 2026'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('My 2026'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'December'));
      await tester.pumpAndSettle();
      expect(find.text('My 2026'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('another month, or all of the year', (tester) async {
      await pump(tester, creations: [made('Card')]);
      await tester.tap(find.byTooltip('Pick another month or year'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jan')); // nothing in it
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nov'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'November'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'All of 2026'));
      await tester.pumpAndSettle();
      expect(find.text('My 2026'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'November'), findsOneWidget);
    });

    testWidgets('fits a small screen, large words, a wide one and the dark', (tester) async {
      for (final (size, text, dark) in const [
        (Size(320, 568), 1.0, false),
        (Size(360, 740), 2.0, true),
        (Size(1200, 800), 1.0, true),
      ]) {
        await pump(tester, creations: [made('Card')], size: size, text: text, dark: dark);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Look inside'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
