import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_api/api_v1.dart' show SnailogApiV1, VisibilityEnum;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/canvas/recording.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/journal_paper.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/showing.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/canvas/turned_frame.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/washi.dart';

import 'support/journal_server.dart';
import 'support/tear.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

class _Member extends Notifier<bool> {
  @override
  bool build() => false;

  void join() => state = true;
}

void main() {
  setUpAll(() async {
    for (final (family, file) in [
      ('packages/snailog_core/Caveat', 'Caveat'),
      ('packages/snailog_core/PlusJakartaSans', 'PlusJakartaSans'),
    ]) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('journals'));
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

  Leaf leaf(int number) => Leaf(
    things: [
      Tape(
        id: 't$number',
        roll: allRolls[number % allRolls.length].id,
        width: 15,
        seed: 3,
        line: [Offset(10, 20.0 + number * 8), Offset(130, 24.0 + number * 8)],
      ),
      Sticker(
        id: 's$number',
        picture: allStickers[number],
        pose: const Pose(Offset(74, 120)),
        size: const Size(60, 60),
      ),
    ],
  );

  test('a page in small is drawn once, and again when the page has changed', () async {
    final shelf = await Shelf.open(folder);
    final book = shelf.current;
    expect(await shelf.thumbs.of(book.pages.first, book.size), isNull, reason: 'nothing on it');
    final page = await shelf.append(book, leaf(1));
    expect(book.pages.last, page);
    final first = (await shelf.thumbs.of(page, book.size))!;
    final drawn = first.lastModifiedSync();
    expect((await shelf.thumbs.of(page, book.size))!.path, first.path);
    expect(first.lastModifiedSync(), drawn);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await shelf.write(page, leaf(2));
    final second = (await shelf.thumbs.of(page, book.size))!;
    expect(second.path, isNot(first.path));
    expect(first.existsSync(), isFalse);
    await shelf.tear(page);
    expect(second.existsSync(), isFalse);
  });

  test('a page that was left is kept as its own, not as the one opened next', () async {
    final shelf = await Shelf.open(folder);
    final one = shelf.page;
    final other = await shelf.append(shelf.current, leaf(4));
    final editor = CanvasEditor(shelf, pro: false)..roomIs(const Size(360, 440));
    await editor.load();
    editor.addSticker(allStickers[2], 1);
    shelf.page = other;
    await editor.save();
    expect((await shelf.read(one)).things.single, isA<Sticker>());
    expect((await shelf.read(other)).things, hasLength(2));
    final before = shelf.changedAt(one);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await editor.save();
    expect(shelf.changedAt(one), before, reason: 'nothing changed, nothing written');
    editor.dispose();
  });

  test('a cover is kept with its photo, and the pictures it had go', () async {
    final shelf = await Shelf.open(folder);
    final book = shelf.current;
    final (photo, source) = (await shelf.addCover([1]), await shelf.addCover([2]));
    final cover = const Cover(color: Color(0xFF123456), print: CoverPrint.dots, named: false)
        .withSticker('heart', scattered: true)
        .withPhoto(photo, source: source, part: const Rect.fromLTRB(0.1, 0, 0.9, 1));
    await shelf.dress(book, name: 'Trips', cover: cover);
    final again = (await Shelf.open(folder)).current;
    expect(again.name, 'Trips');
    expect(again.cover.toJson(), cover.toJson());
    expect(again.cover.color, const Color(0xFF123456));
    final other = await shelf.addCover([3]);
    await shelf.dress(
      book,
      name: 'Trips',
      cover: cover.withPhoto(other, source: source, part: const Rect.fromLTWH(0, 0, 1, 1)),
    );
    expect(shelf.stickerFile(photo).existsSync(), isFalse);
    expect(shelf.stickerFile(source).existsSync(), isTrue);
    await shelf.dress(book, name: 'Trips', cover: book.cover.withoutPhoto());
    expect(shelf.stickerFile(source).existsSync(), isFalse);
    expect(shelf.stickerFile(other).existsSync(), isFalse);
  });

  test('hashtags given at once', () async {
    final shelf = await Shelf.open(folder);
    await shelf.retag('a', ['#Cat', 'cat', ' ']);
    await shelf.retag('paper:b', ['cat', 'bark']);
    expect(shelf.tags['a'], {'cat'});
    expect(shelf.knownTags, ['cat', 'bark']);
    await shelf.retag('a', const []);
    expect((await Shelf.open(folder)).tags.keys, ['paper:b']);
  });

  test('the name leaves a cover that is decorated, and returns when it is bare again', () async {
    final shelf = await Shelf.open(folder);
    final book = shelf.current;
    expect(book.showsName, isTrue);
    await shelf.write(book.front, leaf(2));
    await shelf.save();
    expect(book.showsName, isFalse);
    // One that was decorated before too.
    final again = (await Shelf.open(folder)).current;
    expect(again.showsName, isFalse);
    again.cover = again.cover.withName(true);
    expect(again.showsName, isTrue);
    await shelf.write(book.front, const Leaf());
    expect(book.showsName, isTrue);
  });

  test('washi on a cover counts, also when the book is gone', () async {
    final shelf = await Shelf.open(folder);
    final roll = allRolls[2].id;
    final book = Book(
      id: 'b',
      name: 'B',
      size: BookSize.a6,
      cover: const Cover(color: Color(0xFF123456)),
      pages: ['only'],
    );
    await shelf.addBook(book);
    final all = shelf.left(roll, open: const {}, pro: false);
    final editor = CanvasEditor(shelf, pro: false, cover: book)..roomIs(const Size(360, 440));
    await editor.load();
    editor.things = [
      Tape(id: 't', roll: roll, width: 15, seed: 1, line: const [Offset(0, 9), Offset(100, 9)]),
    ];
    await editor.save();
    expect(editor.left(roll), closeTo(all - 100, 0.5));
    expect((await shelf.read('only')).isEmpty, isTrue);
    editor.dispose();
    final again = await Shelf.open(folder);
    await again.throwBook(again.bookById('b')!);
    await again.burn(again.inBin);
    expect(again.books.map((one) => one.id), isNot(contains('b')));
    expect(again.left(roll, open: const {}, pro: false), closeTo(all - 100, 0.5));
    expect((await again.read('front_b')).isEmpty, isTrue);
  });

  testWidgets('who becomes a member on another page has everything right away', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      final shelf = await Shelf.open();
      for (final id in ['a', 'b']) {
        await shelf.keepPaper(PhotoPaper(id: id, average: const Color(0xFF887766), strength: 0.4));
      }
    });
    final member = NotifierProvider<_Member, bool>(_Member.new);
    final container = ProviderContainer(
      overrides: [hasEverythingProvider.overrideWith((ref) => ref.watch(member))],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const CollectionThingsPage(kind: OwnKind.papers),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    await tester.tap(find.text('Make from a photo'));
    await settle();
    expect(find.text('You made your 2 papers'), findsOneWidget);
    // The PRO page over it, and bought there.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first)..pop();
    unawaited(
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('PRO')))),
    );
    await settle();
    container.read(member.notifier).join();
    await settle();
    navigator.pop();
    await settle();
    await tester.tap(find.text('Make from a photo'));
    await settle();
    expect(find.text('You made your 2 papers'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  testWidgets('from the journals to a book, its pages, and a new one', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final shot = GlobalKey();
    Future<void> settle([int times = 8]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> until(Finder found) async {
      for (var i = 0; i < 150 && found.evaluate().isEmpty; i++) {
        await settle(1);
      }
      expect(found, findsWidgets);
    }

    // The shelf writes in the time of the test, which stands still during `runAsync`.
    Future<void> work(Future<void> Function() what) async {
      var done = false;
      unawaited(what().whenComplete(() => done = true));
      for (var i = 0; i < 100 && !done; i++) {
        await settle(1);
      }
      expect(done, isTrue);
    }

    Future<void> save(String name) async {
      if (_shots.isEmpty) return;
      await tester.runAsync(() async {
        final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await page.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    late Shelf shelf;
    late Future<Shelf> opening;
    await tester.runAsync(() async {
      opening = Shelf.open();
      shelf = await opening;
      for (var i = 1; i <= 5; i++) {
        await shelf.append(shelf.current, leaf(i));
      }
      await shelf.tear(shelf.current.pages.first);
    });
    Widget app(Widget home) => ProviderScope(
      overrides: [hasEverythingProvider.overrideWithValue(false)],
      child: RepaintBoundary(
        key: shot,
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ),
    );

    // On the home page.
    final routes = <String>[];
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.fromLTRB(22, 60, 22, 0),
            child: ListView(
              children: [
                TapedPaper(
                  color: AppTheme.sage,
                  print: PaperPrint.dots,
                  tape: const Color(0xFFF5B63F),
                  pattern: WashiPattern.hearts,
                  label: 'Digital journal',
                  onTap: () {},
                  holdsButton: true,
                  child: JournalPaper(onOpen: (route) async => routes.add(route)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await until(find.byType(Image));
    await settle();
    await save('u1');
    expect(find.byType(Image), findsNWidgets(3));
    await tester.tap(find.text('Ink stamp'));
    await tester.tap(find.text('New page'));
    await settle();
    // There's one journal: nothing to ask.
    expect(routes, ['/canvas/things?kind=stamps&make=1', '/canvas?new=1&book=${shelf.current.id}']);
    await tester.pumpWidget(const SizedBox());

    // That goes past the books, to who sees the new page.
    await tester.pumpWidget(app(const JournalsPage(newPage: true)));
    await until(find.text('Who is this page for?'));
    expect(find.byType(JournalPagesPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await tester.pumpWidget(app(const JournalsPage()));
    await until(find.text('New book'));
    await settle();
    await save('u2');
    // A new one, with a cover of one's own.
    await tester.tap(find.text('New book'));
    await until(find.text('Make the book'));
    await settle();
    await tester.enterText(find.byType(TextField), 'Garden');
    await settle();
    await tester.tap(find.text('B6'));
    await settle(3);
    await save('u7');
    Future<void> show(Finder what) async {
      for (var i = 0; i < 12 && what.hitTestable().evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -90));
        await settle(1);
      }
      expect(what.hitTestable(), findsWidgets);
    }

    await show(find.text('Checks'));
    await tester.tap(find.text('Checks'));
    await show(find.text('Name on the cover'));
    await tester.tap(find.bySemanticsLabel('Sticker').at(2));
    await settle(3);
    await save('u8');
    // As a page: the book is there then, and what's put on it is on its cover.
    for (
      var i = 0;
      i < 8 && find.text('Decorate like a page').hitTestable().evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView).first, const Offset(0, 150));
      await settle(1);
    }
    await tester.tap(find.text('Decorate like a page'));
    await until(find.text('Pens'));
    expect(find.text('Cover'), findsOneWidget);
    expect(find.byTooltip('Add a page'), findsNothing);
    final deco = (tester.state(find.byType(CanvasPage)) as dynamic).editorForTest as CanvasEditor;
    deco
      ..addSticker(allStickers[9], 1)
      ..addSticker(allStickers[4], 1);
    expect(deco.things, hasLength(2));
    await settle(3);
    await save('ub');
    await tester.tap(find.byTooltip('Back'));
    await until(find.text('Edit the book'));
    await until(find.descendant(of: find.byType(Scaffold).last, matching: find.byType(Image)));
    await settle();
    await save('uc');
    final garden = shelf.books.last;
    expect(garden.pages, hasLength(1), reason: 'the cover is no page');
    late Leaf front;
    await work(() async => front = await shelf.read(garden.front));
    expect(front.things, hasLength(2));
    // The label makes room for words of one's own; it's back if it's asked for.
    expect(garden.showsName, isFalse);
    await show(find.text('Name on the cover'));
    bool label() => tester.widget<Switch>(find.byType(Switch)).value;
    expect(label(), isFalse);
    await tester.tap(find.byType(Switch));
    await settle(2);
    expect(label(), isTrue);
    await tester.tap(find.byType(Switch));
    await settle(2);
    await tester.tap(find.text('Keep'));
    await until(find.text('New page'));
    expect(shelf.current.name, 'Garden');
    expect(shelf.current.size, BookSize.b6);
    expect(shelf.current.cover.print, CoverPrint.checks);
    expect(shelf.current.cover.scattered, isTrue);

    // The other one gets a photo, moved a little.
    final daily = shelf.books.first;
    late String source;
    late String photo;
    await work(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..drawColor(const Color(0xFF9CC4D8), BlendMode.src);
      canvas
        ..drawCircle(const Offset(620, 200), 90, Paint()..color = const Color(0xFFF5C84B))
        ..drawRect(const Rect.fromLTWH(0, 420, 900, 280), Paint()..color = const Color(0xFF5C8F62));
      final image = await recorder.endRecording().toImage(900, 700);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      (source, photo) = (await shelf.addCover(png), await shelf.addCover(png));
      await shelf.dress(
        daily,
        name: daily.name,
        cover: daily.cover.withPhoto(
          photo,
          source: source,
          part: const Rect.fromLTRB(0.3, 0, 0.848, 1),
        ),
      );
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(JournalPagesPage(daily.id)));
    await until(find.byTooltip('What to do with this journal'));
    await tester.tap(find.byTooltip('What to do with this journal'));
    await until(find.text('Edit the book'));
    await settle();
    await tester.tap(find.text('Edit the book'));
    await until(find.text('Drag or pinch to choose the part, and turn it if it’s crooked.'));
    expect(find.text('Checks'), findsNothing, reason: 'under a photo no pattern');
    await tester.dragFrom(const Offset(180, 200), const Offset(40, 0));
    await settle(3);
    // Crooked: turned a little, and what's left empty at the corners isn't on the cover.
    await tester.drag(find.byType(Slider), const Offset(40, 0));
    await settle(3);
    await save('u9');
    await tester.tap(find.text('Keep'));
    for (var i = 0; i < 60 && daily.cover.photo == photo; i++) {
      await settle(1);
    }
    await settle(12);
    expect(daily.cover.photo, isNot(photo));
    expect(daily.cover.source, source);
    final Cover(:part, :tilt) = daily.cover;
    expect(tilt, isNot(0));
    expect(Cover.fromJson(daily.cover.toJson(), daily.cover.color).tilt, tilt);
    final frame = TurnedFrame(
      Rect.fromLTRB(part.left * 900, part.top * 700, part.right * 900, part.bottom * 700),
      tilt,
    );
    expect(frame.box.width / frame.box.height, closeTo(148 / 210, 0.001));
    expect(
      (Offset.zero & const Size(900, 700)).inflate(0.01).expandToInclude(frame.bounds),
      (Offset.zero & const Size(900, 700)).inflate(0.01),
    );
    expect(shelf.stickerFile(photo).existsSync(), isFalse);
    await work(() => shelf.dress(daily, name: daily.name, cover: daily.cover.withName(true)));
    shelf
      ..book = daily.id
      ..page = daily.pages.first;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(const JournalsPage()));
    await until(find.text('New book'));
    await settle(12);
    await save('ua');

    await tester.tap(find.text('Pages: 5'));
    await until(find.text('New page'));
    await until(find.byType(Image));
    await settle(30);
    await save('u3');
    // The empty one first, then the newest.
    Offset at(String label) => tester.getTopLeft(find.text(label));
    expect(at('5').dy, moreOrLessEquals(at('New page').dy, epsilon: 4));
    expect(at('4').dy, greaterThan(at('5').dy));
    expect(find.text('Private'), findsWidgets);
    await tester.tap(find.text('New page'));
    await until(find.text('Who is this page for?'));
    await settle();
    await save('ud');
    await tester.tap(find.text('Begin'));
    await until(find.text('Pens'));
    await settle();
    expect(shelf.current.pages, hasLength(6));
    expect(shelf.posts, isEmpty);
    expect(shelf.page, shelf.current.pages.last);
    final canvas = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    (canvas.editorForTest as CanvasEditor).addSticker(allStickers[7], 1);
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await settle(14);
    // There at once, without going through all of them.
    expect(find.text('6').hitTestable(), findsOneWidget);
    // With what was put on it.
    final thumb = find.descendant(
      of: find.ancestor(of: find.text('6'), matching: find.byType(Column)).first,
      matching: find.byType(Image),
    );
    await until(thumb);
    await settle();
    await save('u4');
    late Leaf last;
    await work(() async => last = await shelf.read(shelf.current.pages.last));
    expect(last.things, hasLength(1));

    // An empty last page isn't there twice: it's the new one.
    await work(() => shelf.append(shelf.current));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(JournalPagesPage(shelf.current.id)));
    await until(find.text('New page'));
    expect(find.text('6'), findsOneWidget);
    expect(find.text('7'), findsNothing);
    await tester.tap(find.text('New page'));
    await until(find.text('Who is this page for?'));
    await settle();
    await tester.tap(find.text('Begin'));
    await until(find.text('Pens'));
    expect(shelf.current.pages, hasLength(7));
    expect(shelf.page, shelf.current.pages.last);

    // All that was collected.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(const CollectionThingsPage(kind: OwnKind.stamps)));
    await until(find.byType(ChoiceChip));
    await settle();
    // The buttons on top say what it is already; how it works is still told.
    expect(find.text('All stamps'), findsNothing);
    expect(find.text('Hold one to give it a hashtag.'), findsOneWidget);
    await save('u5');
    for (final (kind, title) in const [
      ('Washi', 'Make your own washi'),
      ('Paper', 'Make from a photo'),
      ('Postage stamps', 'Put a frame on a photo, and what’s in it becomes a stamp.'),
      ('Stickers', 'Make from a photo'),
    ]) {
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, kind));
      await settle(2);
      await tester.tap(find.widgetWithText(ChoiceChip, kind));
      await settle(3);
      expect(find.text(title), findsOneWidget);
    }
    await save('u6');
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('twenty postage stamps are free, more with PRO', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      final shelf = await Shelf.open();
      for (var i = 0; i < CanvasLimits.freePostage; i++) {
        await shelf.addSticker([1], 1, postage: true);
      }
    });
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (final pro in [false, true]) {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(pro),
          overrides: [hasEverythingProvider.overrideWithValue(pro)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CollectionThingsPage(kind: OwnKind.postage),
          ),
        ),
      );
      await settle();
      await tester.tap(find.text('Make from a photo'));
      await settle();
      // A member goes on to the camera.
      expect(find.text('Up to 20 postage stamps are free'), pro ? findsNothing : findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  testWidgets('a book of many pages is looked through some at a time', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    Future<void> settle([int times = 8]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    late Shelf shelf;
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      await shelf.write(shelf.current.pages.first, leaf(1));
      await shelf.insert([for (var i = 1; i < 312; i++) leaf(i % 20)]);
    });
    expect(shelf.current.pages, hasLength(312));
    final shot = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(false)],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(theme: AppTheme.light(), home: JournalPagesPage(shelf.current.id)),
        ),
      ),
    );
    for (var i = 0; i < 100 && find.text('New page').evaluate().isEmpty; i++) {
      await settle(1);
    }
    expect(find.text('283–312 of 312'), findsOneWidget);
    expect(find.text('312'), findsOneWidget);
    await settle(20);
    if (_shots.isNotEmpty) {
      await tester.runAsync(() async {
        final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await page.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/many.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    await tester.tap(find.byTooltip('Next pages'));
    await settle(2);
    expect(find.text('253–282 of 312'), findsOneWidget);
    expect(find.text('282'), findsOneWidget);
    expect(find.text('New page'), findsNothing);
    // To the oldest at once.
    await tester.tap(find.text('253–282 of 312'));
    await settle(4);
    await tester.ensureVisible(find.text('1–12'));
    await settle(2);
    await tester.tap(find.text('1–12'));
    await settle(4);
    expect(find.text('1–12 of 312'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right_rounded))
          .onPressed,
      isNull,
    );
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  testWidgets('a public page: marked, and into the feed with a few words', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    late final Shelf shelf;
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      await shelf.append(shelf.current, leaf(2));
      await shelf.tear(shelf.current.pages.first);
    });
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => JournalPagesPage(shelf.book)),
        GoRoute(
          path: '/feed/items/:id',
          builder: (_, state) => Scaffold(body: Text('feed ${state.pathParameters['id']}')),
        ),
      ],
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hasEverythingProvider.overrideWithValue(true),
          snailogApiProvider.overrideWithValue(SnailogApiV1(PretendServer().dio)),
        ],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
        ),
      ),
    );
    Future<void> settle([int times = 14]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 500 && !done(); i++) {
        await settle(1);
      }
      expect(done(), isTrue);
    }

    Future<void> shot(String name) async {
      if (_shots.isEmpty) return;
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    /// Somebody else than before for the page that's open in the sheet.
    Future<void> sight(String who) async {
      await tester.tap(find.byKey(const Key('page-sight')));
      await settle();
      await tester.tap(find.text(who).last);
      await settle();
      await tester.tap(find.text('Save'));
      await settle();
    }

    await settle();
    await tester.tap(find.text('New page'));
    await settle();
    await tester.tap(find.text('Public'));
    await settle();
    await tester.tap(find.text('Begin'));
    await until(() => find.text('Pens').evaluate().isNotEmpty);
    final page = shelf.page;
    await until(() => shelf.sightOf(page) == VisibilityEnum.public);
    // The one below is still sliding away.
    await settle();
    expect(find.byIcon(Icons.public_rounded), findsOneWidget);
    // ignore: avoid_dynamic_calls
    ((tester.state(find.byType(CanvasPage)) as dynamic).editorForTest as CanvasEditor).addSticker(
      allStickers[7],
      1,
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await until(() => find.text('Show this page in the feed?').evaluate().isNotEmpty);
    await settle();
    await shot('post1');
    // Not finished: it keeps what was typed.
    await tester.enterText(find.byType(TextField).first, 'Sunday at the sea');
    await tester.ensureVisible(find.text('Not yet, it isn’t finished'));
    await tester.tap(find.text('Not yet, it isn’t finished'));
    await settle();
    expect(find.text('Draft'), findsOneWidget);
    expect(shelf.posts[page]!.creation, isNull);
    await shot('post2');
    await tester.tap(find.byTooltip('What to do with this page').first);
    await settle();
    await tester.tap(find.text('Show it in the feed'));
    await settle();
    expect(find.text('Sunday at the sea'), findsOneWidget);
    await shot('post5');
    await tester.ensureVisible(find.text('Show it now'));
    await tester.tap(find.text('Show it now'));
    await until(() => shelf.posts[page]?.photo != null);
    await settle();
    var post = shelf.posts[page]!;
    expect((post.isShown, post.words), (true, 'Sunday at the sea'));
    expect(post.pictures.every((id) => shelf.stickerFile(id).existsSync()), isTrue);
    expect(find.text('Public'), findsOneWidget);
    expect(find.text('Private'), findsOneWidget);
    await shot('post3');

    await tester.tap(find.byTooltip('What to do with this page').first);
    await settle();
    await shot('post4');
    await tester.tap(find.text('See it in the feed'));
    await settle();
    expect(find.text('feed ${post.creation}'), findsOneWidget);
    router.pop();
    await settle();

    // How it was made, to look at first.
    await tester.tap(find.byTooltip('What to do with this page').first);
    await settle();
    await tester.ensureVisible(find.text('Watch how I made it'));
    await tester.tap(find.text('Watch how I made it'));
    await until(() => find.byTooltip('Pause').evaluate().isNotEmpty);
    await settle(8);
    await shot('watch');
    await tester.tap(find.byTooltip('Close').last);
    await settle();

    // With another page, and how they were made.
    await tester.tap(find.byTooltip('What to do with this page').first);
    await settle();
    await tester.tap(find.text('Edit the post'));
    await settle();
    await tester.ensureVisible(find.text('Show how it was made'));
    await tester.tap(find.text('Show how it was made'));
    await tester.tap(find.bySemanticsLabel('Page 1'));
    await settle(3);
    expect(find.text('Pages in this post: 2'), findsOneWidget);
    await shot('post6');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await until(() => shelf.posts[page]!.names.length == 2);
    await settle();
    final other = shelf.current.pages.first;
    expect(shelf.posts.keys, [page]);
    expect(shelf.sightOf(other) == VisibilityEnum.public, isTrue);
    expect(find.text('Public'), findsNWidgets(2));
    await shot('post7');
    await tester.tap(find.byTooltip('What to do with this page').first);
    await settle();
    await shot('post8');
    // As high as the screen by now, so there's nothing beside it to tap.
    await tester.binding.handlePopRoute();
    await settle();
    await tester.tap(find.byTooltip('What to do with this page').last);
    await settle();
    await tester.tap(find.text('Take it out of this post'));
    await settle();
    await shot('as5');
    await tester.tap(find.text('Take it out'));
    await settle();
    expect(shelf.posts[page]!.more, isEmpty);
    expect(shelf.sightOf(other) == VisibilityEnum.public, isFalse);
    await until(
      () => shelf.posts[page]!.pictures.every((id) => shelf.stickerFile(id).existsSync()),
    );
    post = shelf.posts[page]!;
    await tester.tap(find.byTooltip('What to do with this page').first);
    await settle();
    await sight('Private');
    await shot('as6');
    await tester.tap(find.text('Cancel'));
    await settle();
    expect(shelf.sightOf(page), VisibilityEnum.public);
    await tester.tap(find.byTooltip('What to do with this page').first);
    await settle();
    await sight('Private');
    await tester.tap(find.text('Make it private'));
    await settle();
    expect(shelf.sightOf(page), VisibilityEnum.private);
    // Back again as the same one, with nothing to fill in.
    await tester.tap(find.byTooltip('What to do with this page').first);
    await settle();
    await sight('Public');
    await shot('as7');
    expect(shelf.sightOf(page), VisibilityEnum.private);
    await tester.tap(find.text('Make it public'));
    await settle();
    expect(shelf.posts[page]!.toJson(), post.toJson());
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  testWidgets('what others see is the page as it is now', (tester) async {
    await tester.runAsync(() async {
      final shelf = await Shelf.open(folder);
      final size = shelf.current.size;
      final page = await shelf.append(shelf.current, leaf(1));
      expect(await shelf.renewShown(page, size), isTrue);
      expect(shelf.posts, isEmpty, reason: 'private');
      await shelf.showPage(page, words: 'One', tags: ['cat']);
      expect(await shelf.renewShown(page, size), isTrue);
      final first = shelf.posts[page]!;
      final bytes = shelf.stickerFile(first.photo!).readAsBytesSync();
      expect(bytes.take(2), [0xFF, 0xD8]);
      expect(first.photo, startsWith('shown_${page}_'));
      await shelf.renewShown(page, size);
      expect(shelf.posts[page]!.photo, first.photo, reason: 'nothing changed');
      await shelf.write(page, leaf(3));
      await shelf.renewShown(page, size);
      final second = shelf.posts[page]!;
      expect(second.photo, isNot(first.photo));
      expect((second.creation, second.words), (first.creation, 'One'));
      expect(shelf.stickerFile(first.photo!).existsSync(), isFalse);
      // With another page and how they were made; the frames say only where something is.
      final next = await shelf.append(
        shelf.current,
        const Leaf(
          things: [Photo(id: 'p', picture: 'none', pose: Pose(Offset(60, 60)), size: Size(80, 60))],
        ),
      );
      await shelf.letSee(next, VisibilityEnum.public);
      await shelf.showPage(page, words: 'Two', tags: [], more: [next], making: true);
      expect(shelf.posts.keys, [page]);
      expect(shelf.hostOf(next), page);
      expect(await shelf.renewShown(page, size), isFalse, reason: 'its photo isn’t here');
      await shelf.write(next, leaf(4));
      expect(await shelf.renewShown(page, size), isTrue);
      final two = shelf.posts[page]!;
      // Large, small, and what it was made with.
      expect((two.names.length, two.pictures.length), (2, 6));
      expect(two.used, hasLength(2));
      expect(two.used.first.map((one) => one['kind']), ['washi', 'sticker', 'paper']);
      // They're from before anything was recorded: played as they are, once.
      expect(shelf.recordedPieces(), hasLength(2));
      await shelf.renewShown(page, size);
      expect(shelf.recordedPieces(), hasLength(2));
      final [piece] = shelf.recordedPieces(page);
      final played = Recording.of([shelf.recordingFile(piece).readAsBytesSync()])!;
      expect(played.at(0).things, isEmpty);
      expect(played.at(1).things, hasLength((await shelf.read(page)).things.length));
      expect(two.layouts, [null, null]);
      expect(two.pictures.every((id) => shelf.stickerFile(id).existsSync()), isTrue);
      await shelf.tear(next);
      expect(shelf.posts[page]!.names, [two.photo]);
      expect(shelf.posts[page]!.used, hasLength(1));
      // What it was made with isn't for others after all, and then it is.
      final looks = shelf.stickerFile('${two.photo}_u');
      expect(looks.existsSync(), isTrue);
      await shelf.showPage(page, words: '', tags: [], unlisted: true);
      expect(await shelf.renewShown(page, size), isTrue);
      expect((shelf.posts[page]!.used.length, looks.existsSync()), (0, false));
      await shelf.showPage(page, words: '', tags: [], unlisted: false);
      expect(await shelf.renewShown(page, size), isTrue);
      expect((shelf.posts[page]!.used.length, looks.existsSync()), (1, true));
      expect(shelf.stickerFile(two.names.last).existsSync(), isFalse);
      await shelf.showPage(page, words: 'One', tags: ['cat'], making: false);
      await shelf.renewShown(page, size);
      final last = shelf.posts[page]!;
      // Kept, and gone with the page.
      final again = await Shelf.open(folder);
      expect(again.posts[page]!.toJson(), last.toJson());
      await again.tear(page);
      expect(again.posts, isEmpty);
      expect(again.stickerFile(last.photo!).existsSync(), isFalse);
    });
  });

  testWidgets('washi that was made anew looks like that to others too', (tester) async {
    await tester.runAsync(() async {
      final shelf = await Shelf.open(folder);
      OwnWashi own(Color color) => OwnWashi(id: 'own_1', color: color, pictures: const []);
      await shelf.keepWashi(own(const Color(0xFFDD2200)));
      final page = await shelf.append(
        shelf.current,
        const Leaf(
          things: [
            Tape(id: 't', roll: 'own_1', width: 15, seed: 3, line: [Offset(9, 20), Offset(99, 20)]),
          ],
        ),
      );
      final other = await shelf.append(shelf.current, leaf(2));
      for (final one in [page, other]) {
        await shelf.showPage(one, words: '', tags: const []);
      }
      await shelf.renewAll();
      final (first, same) = (shelf.posts[page]!.photo, shelf.posts[other]!.photo);
      expect([first, same], everyElement(isNotNull));
      await shelf.renewAll();
      expect(shelf.posts[page]!.photo, first, reason: 'nothing changed');
      await shelf.keepWashi(own(const Color(0xFF0022DD)));
      await shelf.renewAll();
      expect(shelf.posts[page]!.photo, isNot(first));
      expect(shelf.posts[other]!.photo, same, reason: 'it has none of it');
    });
  });

  testWidgets('a last page that’s still on its way isn’t taken for an empty one', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    late Shelf shelf;
    const last = 'made_on_another_phone';
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      await shelf.append(shelf.current, leaf(1));
      // The book has it already, and what's on it is still to come.
      shelf.current.pages.add(last);
      shelf.coming = {last};
    });
    final pages = shelf.current.pages.length;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(true)],
        child: MaterialApp(theme: AppTheme.light(), home: JournalPagesPage(shelf.current.id)),
      ),
    );
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 300 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue);
    }

    await until(() => find.byIcon(Icons.cloud_download_outlined).evaluate().isNotEmpty);
    await tester.tap(find.text('New page'));
    await until(() => find.text('Public').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Begin'));
    await until(() => find.text('Pens').evaluate().isNotEmpty);
    expect(shelf.current.pages, hasLength(pages + 1));
    expect(shelf.page, isNot(last));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(seconds: 1));
  });

  test('a layout has where things are, and nothing of what they are', () {
    final layout = layoutOf(
      Leaf(
        things: [
          ...leaf(1).things,
          const Photo(id: 'p', picture: 'secret', pose: Pose(Offset(60, 60)), size: Size(80, 60)),
          const Words(
            id: 'w',
            text: 'Dear diary',
            style: WordStyle(),
            pose: Pose(Offset(70, 120)),
            size: Size(60, 20),
          ),
        ],
      ),
      BookSize.a5,
    )!;
    final things = layout['things']! as List<Object?>;
    expect(things.length, 2);
    expect(things.toString(), isNot(anyOf(contains('secret'), contains('diary'))));
    expect(Leaf.fromJson({'things': things}).things.whereType<Frame>().length, 2);
  });

  testWidgets('a page set out like one from the feed', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    late final Shelf shelf;
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      await shelf.append(shelf.current, leaf(2));
    });
    final before = shelf.pageCount;
    final layout = {
      'width': 148.0,
      'height': 210.0,
      'things': [const Frame(id: 'a', pose: Pose(Offset(74, 60)), size: Size(100, 70)).toJson()],
    };
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(true)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) =>
                  TextButton(onPressed: () => useLayout(context, layout), child: const Text('go')),
            ),
          ),
        ),
      ),
    );
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue);
    }

    await tester.tap(find.text('go'));
    await until(() => find.text('Begin').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Begin'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Begin'));
    await until(() => find.text('Pens').evaluate().isNotEmpty);
    expect(shelf.pageCount, before + 1);
    late final Leaf made;
    await tester.runAsync(() async => made = await shelf.read(shelf.current.pages.last));
    expect(made.things.single, isA<Frame>());
    expect(shelf.sightOf(shelf.current.pages.last) == VisibilityEnum.public, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
