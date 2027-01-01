import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/hand.dart';
import 'package:snailog_core/src/features/canvas/hand_reader.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/handwriting.dart';
import 'support/shots.dart';

class _Bell extends PlanBell {
  @override
  Future<void> open(ValueChanged<String> onTap) async {}
  @override
  Future<void> set(List<PlanRing> rings, {bool signedOut = false}) async {}
  @override
  Future<bool> ask() async => true;
  @override
  Future<bool> isExact() async => true;
}

/// Days, figures and headings in someone's own handwriting, each written once.
void main() {
  setUpAll(() => loadLetters(always: true));
  final day = DateTime(2027, 1, 7);
  late Directory folder;
  late Shelf shelf;
  setUp(() => folder = Directory.systemTemp.createTempSync('penning'));
  tearDown(() async {
    appLanguage = AppLanguage.english;
    for (var i = 0; folder.existsSync(); i++) {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        if (i == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Future<void> settle(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> becomes(WidgetTester tester, Object? Function() what, Object? wanted) async {
    final fits = wrapMatcher(wanted);
    for (var i = 0; i < 200 && !fits.matches(what(), {}); i++) {
      await settle(tester, 1);
    }
    expect(what(), wanted);
    await settle(tester, 2);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await becomes(tester, () => what.evaluate().length, greaterThan(0));
    await tester.ensureVisible(what.first);
    await tester.pump();
    await tester.tap(what.first);
    await settle(tester);
  }

  Future<void> begin(
    WidgetTester tester, {
    Size size = const Size(360, 800),
    PlanLook look = const PlanLook(),
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      await shelf.addPlanner(
        Book(
          id: 'b1',
          name: 'Harianku',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF84492A)),
          pages: [planPage('b1', look.each.startOf(day))],
        ),
        look,
        day,
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hasEverythingProvider.overrideWithValue(false),
          planBellProvider.overrideWithValue(_Bell()),
          handReaderProvider.overrideWithValue(HandReader()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          locale: Locale(appLanguage == AppLanguage.indonesian ? 'id' : 'en'),
          supportedLocales: const [Locale('en'), Locale('id')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: PlannerPage('b1', day: day),
        ),
      ),
    );
    await settle(tester, 20);
  }

  /// Writes [word] on the pad, in the middle of it and as large as it fits.
  Future<void> write(WidgetTester tester, String word, {int pointer = 90}) async {
    final box = tester.getRect(find.byKey(const Key('pen-pad')));
    final row = writtenRow(word);
    final dot = (box.width - 60) / Hand.widthOf(row).clamp(16, 200);
    for (final (index, stroke) in row.indexed) {
      Offset at(Offset point) =>
          box.topLeft + const Offset(30, 0) + Offset(point.dx, point.dy) * dot.clamp(1, 9.5);
      final points = Hand.full(stroke).points;
      final finger = await tester.startGesture(at(points.first), pointer: pointer + index);
      for (final point in points.skip(1)) {
        await finger.moveTo(at(point));
      }
      await finger.up();
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Map<String, Hand> pens() => shelf.plans.pens;

  testWidgets('each day, figure and heading is written once, for every page', (tester) async {
    appLanguage = AppLanguage.indonesian;
    await begin(tester);
    await tap(tester, find.byIcon(Icons.more_vert_rounded));
    await tap(tester, find.text('Hari dan judul tulisan tangan'));
    expect(find.text('Tulis “Senin”'), findsOneWidget);
    expect(find.text('0 dari 7'), findsOneWidget);
    await shot(tester, 'pen1');
    await write(tester, 'Senin');
    await shot(tester, 'pen2');
    await tap(tester, find.text('Berikutnya: Selasa'));
    await becomes(tester, () => pens().keys, ['senin']);
    // Nobody's pen: it has the colour of what it stands for.
    expect(pens()['senin']!.strokes.every((one) => one.color == Hand.ink), isTrue);
    // One that's left out stays in letters.
    expect(find.text('Tulis “Selasa”'), findsOneWidget);
    await tap(tester, find.text('Lewati'));
    expect(find.text('Tulis “Rabu”'), findsOneWidget);
    await tap(tester, find.text('Kamis'));
    await write(tester, 'Kamis');
    // It's kept without being told to.
    await becomes(tester, () => pens().length, 2);
    await shot(tester, 'pen3');
    // All of it gone, and back again.
    await tap(tester, find.byTooltip('Kosongkan baris ini'));
    await becomes(tester, () => pens().length, 1);
    await tap(tester, find.byTooltip('Batalkan'));
    await becomes(tester, () => pens().length, 2);
    for (final (index, word) in const [
      'Tugas',
      'Jadwal',
      'Catatan',
      '0',
      '2',
      '7',
      'Januari',
    ].indexed) {
      await tap(
        tester,
        find.text(word).hitTestable().evaluate().isEmpty
            ? find.text(word)
            : find.text(word).hitTestable(),
      );
      await write(tester, word, pointer: 200 + index * 40);
    }
    await shot(tester, 'pen4');
    await tester.tap(find.byTooltip('Kembali'));
    await becomes(tester, () => pens().length, 9);
    Leaf? now;
    unawaited(shelf.dayOn(shelf.bookById('b1')!, day).then((one) => now = one.$2));
    await becomes(tester, () => now != null, true);
    final page = now!;
    Words at(String id) => page.things.firstWhere((one) => one.id == id) as Words;
    expect(at('plan.day.0').hand, isNotNull);
    expect(at('plan.title.task').hand, isNotNull);
    // All figures and the month of that date are there.
    expect(at('plan.date.0').hand, isNotNull);
    expect(at('plan.title.habit').hand, isNull);
    await settle(tester, 20);
    await shot(tester, 'pen5');
  });

  testWidgets('a planner can show letters all the same', (tester) async {
    await begin(tester, look: const PlanLook(penned: false));
    await tap(tester, find.byIcon(Icons.more_vert_rounded));
    await tap(tester, find.text('Days and headings by hand'));
    await tap(tester, find.text('Show my handwriting in this planner'));
    await becomes(tester, () => shelf.plans.looks['b1']!.penned, isTrue);
    await becomes(
      tester,
      () => find.text('Show my handwriting in this planner').evaluate().length,
      0,
    );
  });

  for (final each in PlanEach.values) {
    testWidgets('what there is to write for a planner of one ${each.name}', (tester) async {
      await begin(
        tester,
        size: const Size(1194, 834),
        look: const PlanLook().but(each: each),
      );
      await tap(tester, find.byIcon(Icons.more_vert_rounded));
      await tap(tester, find.text('Days and headings by hand'));
      await shot(tester, 'pen_${each.name}');
      expect(find.text('0 of 10'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
