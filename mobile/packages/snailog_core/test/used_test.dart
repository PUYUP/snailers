import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/canvas/used.dart';
import 'package:snailog_core/src/features/canvas/used_view.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_api/api_v1.dart' show Stats;
import 'package:snailog_core/snailog_core.dart' show hobbyProvider;
import 'package:snailog_core/src/features/stats/stats_page.dart';
import 'package:snailog_core/src/features/stats/stats_providers.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'stats_test.dart' show statsJson;
import 'support/hobbies.dart';

const _shots = String.fromEnvironment('SHOTS');

void main() {
  setUpAll(() async {
    for (final file in ['Caveat', 'PlusJakartaSans']) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(
        'packages/snailog_core/$file',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('used'));
  tearDown(() async {
    // A page that was just left can still be on its way to its file.
    for (var i = 0; folder.existsSync(); i++) {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        if (i == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Stroke stroke(Nib nib, Offset at, {String? print, int color = 0xFFD9574A}) => Stroke(
    nib: nib,
    color: Color(color),
    size: 1,
    points: [at, if (nib != Nib.stamp) at + const Offset(20, 4)],
    print: print,
  );

  Leaf page() => Leaf(
    things: [
      for (final (index, (roll, length)) in [('/2', 100.0), ('/2', 24.0), ('/1', 3.0)].indexed)
        Tape(
          id: 't$index',
          roll: roll,
          width: 15,
          seed: 1,
          line: [Offset(10, 20.0 + index * 20), Offset(10 + length, 20.0 + index * 20)],
        ),
      Sticker(
        id: 's',
        picture: allStickers[1],
        pose: const Pose(Offset(74, 110)),
        size: const Size(40, 40),
      ),
      Ink.drawn('i', [
        stroke(Nib.stamp, const Offset(30, 150), print: allStickers[3]),
        stroke(Nib.stamp, const Offset(60, 150), print: allStickers[3]),
      ]),
      Ink.drawn('d', [
        stroke(Nib.stamp, const Offset(90, 150), print: 'round:2026-12-28'),
        stroke(Nib.stamp, const Offset(110, 150), print: 'round:2026-12-29'),
      ]),
      Ink.drawn('b', [
        stroke(Nib.brush, const Offset(20, 180), color: 0xFF4F7FA8),
        stroke(Nib.pencil, const Offset(60, 180)),
      ]),
      Ink.drawn('r', [stroke(Nib.rule, const Offset(20, 190))]).marked(printed: true),
      const Frame(
        id: 'f',
        pose: Pose(Offset(110, 110)),
        size: Size(30, 28),
        form: FrameForm.heart,
        filled: Color(0xFFF7CFDC),
      ),
      const Words(
        id: 'w',
        text: 'Hello',
        style: WordStyle(),
        pose: Pose(Offset(40, 200)),
        size: Size(30, 10),
      ),
    ],
  );

  test('a page is counted: washi by length, prints and stickers by number', () {
    final used = usedOn(page());
    expect(
      [for (final one in used) (one.kind.name, one.id, one.amount)],
      [
        ('washi', '/2', 124.0),
        ('washi', '/1', 3.0),
        ('sticker', allStickers[1], 1.0),
        ('stamp', allStickers[3], 2.0),
        ('stamp', 'round', 2.0),
        ('shape', 'heart', 1.0),
        ('pen', 'brush', null),
        ('pen', 'pencil', null),
        ('font', 'Caveat', null),
        ('paper', 'fffffdf7/dots', null),
      ],
    );
    final twice = usedOnAll([used, used]);
    expect((twice.first.amount, twice.first.pages, used.first.pages), (248, 2, 1));
    expect(usedName(UsedKind.stamp, 'round'), 'Date');
    expect(usedName(UsedKind.paper, 'fffffdf7/dots'), 'Dots');
    expect(
      usedName(
        UsedKind.sticker,
        'mine',
        tags: {
          'mine': {'cat'},
        },
      ),
      '#cat',
    );
    expect(usedName(UsedKind.sticker, 'mine'), 'Handmade');
    expect(coloursOn(page()).keys.first, 0xFFD9574A);
  });

  test('lengths as they are written', () {
    addTearDown(() => appLanguage = AppLanguage.english);
    expect([lengthText(3), lengthText(124.04), lengthText(3270)], ['0.3 cm', '12.4 cm', '3.27 m']);
    appLanguage = AppLanguage.indonesian;
    expect(lengthText(124), '12,4 cm');
  });

  test('journals add up, by the month a page was begun', () async {
    final shelf = await Shelf.open(folder);
    final now = DateTime.now();
    final old = DateTime(now.year, now.month - 2, 3).microsecondsSinceEpoch.toRadixString(36);
    shelf.current.pages.add('${old}abc');
    await shelf.write('${old}abc', page());
    final id = await shelf.append(shelf.current, page());
    expect(madeAt(id)!.difference(now).inMinutes, 0);
    expect(madeAt('01900000-0000'), isNull);
    final all = await shelf.sum();
    expect((all.pages, all.washi), (2, 254)); // the empty first one isn't counted
    expect([for (final one in all.months) one.pages], [1, 0, 1]);
    expect([for (final one in all.begun) one.page], [id, '${old}abc']); // the newest first
    final today = DateTime(now.year, now.month, now.day);
    expect((await shelf.sum(from: today, to: today)).pages, 1);
    // Counted anew once it's written again.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await shelf.write(id, const Leaf());
    expect((await shelf.sum()).pages, 1);
    expect((await shelf.usedInBook(shelf.current)).first.amount, 124);
  });

  testWidgets('what was used on a page, and where', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    late final String id;
    await tester.runAsync(() async {
      final shelf = await Shelf.open();
      id = await shelf.append(shelf.current, page());
    });
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(false)],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: CanvasPage(page: id),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    Future<void> save(String name) async {
      if (_shots.isEmpty) return;
      await tester.runAsync(() async {
        final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await settle();
    await tester.tap(find.byTooltip('Paper and layouts'));
    await settle();
    await save('used0');
    await tester.tap(find.text('What was used'));
    await settle();
    expect(find.byType(UsedSheet), findsOneWidget);
    expect(find.text('12.4 cm'), findsOneWidget);
    expect(find.text('2×'), findsNWidgets(2));
    await save('used1');
    await tester.tap(find.text('12.4 cm'));
    await settle();
    expect(find.byType(UsedSheet), findsNothing);
    final state = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    expect((state.editorForTest as CanvasEditor).chosen, {'t0', 't1'});
    await save('used2');
    // The clock begins with the first change.
    expect(find.text('0:01'), findsNothing);
    // ignore: avoid_dynamic_calls
    final editor = state.editorForTest as CanvasEditor..addSticker(allStickers.first, 1);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1100)));
    await tester.pump(const Duration(seconds: 1));
    expect(editor.counting, isTrue);
    expect(find.textContaining(RegExp(r'^0:0[1-3]$')), findsOneWidget);
    await save('clock');
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  testWidgets('in the statistics: the sums for everyone, the favourites with PRO', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 2400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final now = DateTime.now();
    final old = DateTime(now.year, now.month - 2, 3).microsecondsSinceEpoch.toRadixString(36);
    late final JournalSum sum;
    await tester.runAsync(() async {
      final shelf = await Shelf.open();
      shelf.current.pages.add('${old}abc');
      await shelf.write('${old}abc', page());
      await shelf.append(shelf.current, page());
      await shelf.append(shelf.current, page());
      sum = await shelf.sum();
    });
    // Nobody on paper yet.
    final nothing = Stats.fromJson(
      statsJson({'creations': 0, 'timed': 0, 'purchases': 0, 'active_days': 0}),
    );
    for (final pro in [false, true]) {
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            hobbyProvider.overrideWithValue(journalApp),
            hasEverythingProvider.overrideWithValue(pro),
            statsProvider.overrideWith((ref, range) async => nothing),
            journalSumProvider.overrideWith((ref, range) async => sum),
          ],
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              home: const StatsPage(),
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 200));
      }
      if (_shots.isNotEmpty) {
        await tester.runAsync(() async {
          final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final png = await (await box.toImage(pixelRatio: 2))
              .toByteData(format: ui.ImageByteFormat.png);
          File('$_shots/sum_$pro.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
      expect(find.text('38.1 cm'), findsOneWidget);
      expect(find.text('A snail needs 6 minutes to crawl along all that washi.'), findsOneWidget);
      expect(find.text('See snailog PRO'), pro ? findsNothing : findsOneWidget);
      expect(find.text('Your colours'), pro ? findsOneWidget : findsNothing);
      if (!pro) continue;
      expect(find.text('37.2 cm'), findsOneWidget);
      await tester.tap(find.text('Stamps'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('6×'), findsNWidgets(2));
    }
    await tester.pumpWidget(const SizedBox());
  });
}
