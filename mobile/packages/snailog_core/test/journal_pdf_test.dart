import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/book/book_maker.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/journal_pdf.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/features/share/share_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';
import 'support/hobbies.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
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
  setUp(() => folder = Directory.systemTemp.createTempSync('pdf'));
  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  test('a file has the name of the book, without what a phone can’t write', () {
    expect(JournalPrint.fileName('Harian: 2026/27?', 'pdf'), 'snailog-Harian-2026-27.pdf');
    expect(JournalPrint.fileName('手帳', 'jpg', page: 3), 'snailog-手帳-3.jpg');
    expect(JournalPrint.fileName('../..', 'pdf'), 'snailog.pdf');
  });

  Sticker sticker(String id, String picture, Offset at) =>
      Sticker(id: id, picture: picture, size: const Size(50, 50), pose: Pose(at));

  /// A book with three pages with something on them, the last of them half off the page, and
  /// an empty one after those.
  Future<Shelf> filled({String? third}) async {
    final shelf = await Shelf.open();
    final book = shelf.current;
    final leaves = [
      Leaf(
        paper: const Paper(color: Color(0xFFB7D3C4)),
        things: [
          const Tape(
            id: 't',
            roll: '/2',
            width: 15,
            seed: 4,
            line: [Offset(10, 40), Offset(120, 44)],
          ),
          sticker('a', allStickers[0], const Offset(70, 100)),
        ],
      ),
      Leaf(things: [sticker('b', allStickers[1], const Offset(70, 100))]),
      Leaf(things: [sticker('c', third ?? allStickers[2], Offset(book.size.width, 100))]),
    ];
    await shelf.write(book.pages.first, leaves.first);
    for (final leaf in leaves.skip(1)) {
      await shelf.append(book, leaf);
    }
    await shelf.append(book, const Leaf());
    await shelf.write(
      book.front,
      Leaf(things: [sticker('f', allStickers[4], const Offset(90, 160))]),
    );
    return shelf;
  }

  late List<(String, Uint8List)> shared;
  final shot = GlobalKey();

  Future<void> settle(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> until(WidgetTester tester, bool Function() there) async {
    for (var i = 0; i < 300 && !there(); i++) {
      await settle(tester, 1);
    }
    expect(there(), isTrue);
  }

  Future<void> save(WidgetTester tester, String name) => tester.runAsync(() async {
    if (_shots.isEmpty) return;
    final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final png = await (await page.toImage(pixelRatio: 2))
        .toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });

  Future<Shelf> open(WidgetTester tester, {required bool pro, String? third}) async {
    shared = [];
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final shelf = (await tester.runAsync(() => filled(third: third)))!;
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            hasEverythingProvider.overrideWithValue(pro),
            hobbyProvider.overrideWithValue(journalApp),
            preferencesProvider.overrideWithValue(preferences),
            myProfileProvider.overrideWith((ref) async => profile()),
            sharePicturesProvider.overrideWithValue((files, _) async {
              shared.addAll([for (final file in files) (file.name, file.bytes)]);
            }),
            shareBookProvider.overrideWithValue(
              (XFile file, name, _) async => shared.add((name, await file.readAsBytes())),
            ),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, _) => JournalPagesPage(shelf.current.id)),
                GoRoute(path: '/pro', builder: (_, _) => const Text('PRO PAGE')),
              ],
            ),
          ),
        ),
      ),
    );
    await until(tester, () => find.byTooltip('What to do with this journal').evaluate().isNotEmpty);
    return shelf;
  }

  Future<void> toPdf(WidgetTester tester) async {
    await tester.tap(find.byTooltip('What to do with this journal'));
    await until(tester, () => find.text('Download as PDF').hitTestable().evaluate().isNotEmpty);
    await settle(tester, 3);
    await tester.tap(find.text('Download as PDF'));
  }

  /// The JPEGs in a PDF.
  List<img.Image> pagesIn(Uint8List pdf) {
    final text = latin1.decode(pdf);
    return [
      for (final one in RegExp(r'/DCTDecode /Length (\d+) >>\nstream\n').allMatches(text))
        img.decodeJpg(Uint8List.sublistView(pdf, one.end, one.end + int.parse(one[1]!)))!,
    ];
  }

  testWidgets('a journal is a PDF with its cover, each page as large as it is', (tester) async {
    final shelf = await open(tester, pro: true);
    await toPdf(tester);
    await settle(tester);
    // The empty one at the end isn't in it.
    expect(find.textContaining('Pages: 4 · A5'), findsOneWidget);
    expect(find.text('From page 1 to 3'), findsOneWidget);
    await settle(tester, 40);
    await save(tester, 'p1');
    await tester.tap(find.text('Download PDF'));
    await tester.pump();
    expect(find.text('Making page 1 of 4'), findsOneWidget);
    await save(tester, 'p2');
    await until(tester, () => shared.isNotEmpty);
    await settle(tester);
    final (name, pdf) = shared.single;
    expect(name, JournalPrint.fileName(shelf.current.name, 'pdf'));
    final text = latin1.decode(pdf);
    expect(text, contains('/Count 4 '));
    expect(text, contains('/MediaBox [0 0 419.53 595.28]'));
    expect(text, contains('/Width 1503 /Height 2133'));
    if (_shots.isNotEmpty) File('$_shots/journal.pdf').writeAsBytesSync(pdf);
    // Colour up to the corners: it's cut there, or printed to the edge.
    final pages = (await tester.runAsync(() async => pagesIn(pdf)))!;
    for (final (at, colour) in [
      (0, shelf.current.cover.color),
      (1, const Color(0xFFB7D3C4)),
      (2, const Paper().color),
    ]) {
      final corner = pages[at].getPixel(1501, 1);
      expect(corner.r, closeTo(colour.r * 255, 6), reason: '$at');
      expect(corner.g, closeTo(colour.g * 255, 6), reason: '$at');
      expect(corner.b, closeTo(colour.b * 255, 6), reason: '$at');
    }

    // It's there already the second time, but not with something else chosen.
    await tester.tap(find.text('Download PDF'));
    await until(tester, () => shared.length == 2);
    await tester.tap(find.text('With the cover'));
    await settle(tester, 2);
    expect(find.textContaining('Pages: 3 · A5'), findsOneWidget);
    await tester.tap(find.text('Download PDF'));
    await until(tester, () => shared.length == 3);
    expect(latin1.decode(shared.last.$2), contains('/Count 3 '));
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('choosing is free, the PDF comes with PRO', (tester) async {
    await open(tester, pro: false);
    await toPdf(tester);
    await settle(tester);
    expect(find.text('PRO'), findsOneWidget);
    await tester.tap(find.text('Download PDF'));
    await settle(tester);
    expect(find.text('PRO PAGE'), findsOneWidget);
    expect(shared, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('what isn’t on the phone yet is told before it’s printed', (tester) async {
    await open(tester, pro: true, third: 'cut_far_away');
    await toPdf(tester);
    await settle(tester);
    await tester.tap(find.text('Download PDF'));
    await until(tester, () => find.text('Something is missing').evaluate().isNotEmpty);
    await settle(tester, 4);
    expect(find.textContaining('yet: 3.'), findsOneWidget);
    expect(shared, isEmpty);
    await tester.tap(find.text('Use it anyway'));
    await until(tester, () => shared.isNotEmpty);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('it can be stopped, and nothing is left of it', (tester) async {
    await open(tester, pro: true);
    await toPdf(tester);
    await settle(tester);
    await tester.tap(find.text('Download PDF'));
    await tester.pump();
    await tester.tap(find.text('Stop'));
    await settle(tester, 60);
    expect(find.text('Download PDF'), findsOneWidget);
    expect(shared, isEmpty);
    expect(Directory('${folder.path}/books').listSync(), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  testWidgets('one page is a picture, for everyone', (tester) async {
    await open(tester, pro: false);
    await settle(tester);
    await tester.tap(find.byTooltip('What to do with this page').at(1));
    await settle(tester);
    await save(tester, 'p3');
    await tester.tap(find.widgetWithText(FilledButton, 'Share'));
    await settle(tester, 40);
    await save(tester, 'p4');
    await tester.tap(find.bySemanticsLabel('Page 1'));
    await settle(tester, 40);
    await save(tester, 'p5');
    await tester.tap(find.bySemanticsLabel('Page 1'));
    await tester.tap(find.text('Video'));
    await settle(tester, 20);
    await save(tester, 'p6');
    expect(find.text('snailog journal · @ana'), findsOneWidget);
    await tester.tap(find.text('Plain'));
    await settle(tester, 20);
    await save(tester, 'p7');
    await tester.tap(find.widgetWithText(FilledButton, 'Share'));
    await until(tester, () => shared.isNotEmpty);
    final (name, jpeg) = shared.single;
    expect(name, endsWith('-2.jpg'));
    final picture = (await tester.runAsync(() async => img.decodeJpg(jpeg)))!;
    expect((picture.width, picture.height), (1503, 2133));
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });
}
