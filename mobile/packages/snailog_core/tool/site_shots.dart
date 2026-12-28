import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart'
    show Home, HomePart, NotificationsClient, StatsSummary, UnreadCount;
import 'package:snailog_core/snailog_core.dart' show hobbyProvider;
import 'package:snailog_core/src/features/canvas/journal_paper.dart' show journalPeekProvider;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart'
    show myProfileProvider;
import 'package:snailog_core/src/features/home/app_home_page.dart';
import 'package:snailog_core/src/features/home/home_order.dart' show hasDigitalProvider;
import 'package:snailog_core/src/features/home/home_providers.dart' show homeProvider;
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart'
    show notificationsApiProvider;
import 'package:snailog_core/src/features/stats/year_page.dart' show todayProvider;
import 'package:snailog_core/src/theme/app_theme.dart';

import '../test/support/fake_feed.dart' show profile;
import '../test/support/hobbies.dart' show journalApp;

/// Pictures of the app for snailog.com and for Google Play, as it is on a phone and a tablet:
/// `flutter test tool/site_shots.dart --dart-define=SHOTS=/some/folder --dart-define=PHOTOS=/other`,
/// then `cwebp`. In PHOTOS are 1.jpg to 6.jpg: pages on paper, for the home page.
const _shots = String.fromEnvironment('SHOTS'), _photos = String.fromEnvironment('PHOTOS');

const _phone = Size(393, 852), _tablet = Size(800, 1280);

void main() {
  setUpAll(() async {
    final flutter = File(Platform.resolvedExecutable).parent.parent.parent.path;
    for (final (family, file) in [
      ('MaterialIcons', '$flutter/material_fonts/MaterialIcons-Regular.otf'),
      ('packages/snailog_core/Caveat', 'assets/fonts/Caveat.ttf'),
      ('packages/snailog_core/PlusJakartaSans', 'assets/fonts/PlusJakartaSans.ttf'),
    ]) {
      final bytes = File(file).readAsBytesSync();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('site'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Size size,
    Widget page, {
    List<Override> overrides = const [],
    List<Leaf> leaves = const [],
  }) async {
    final (:top, :bottom) = size == _phone ? (top: 30.0, bottom: 20.0) : (top: 24.0, bottom: 10.0);
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2
      ..padding = FakeViewPadding(top: top * 2, bottom: bottom * 2);
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final peek = <File>[];
    await tester.runAsync(() async {
      final shelf = await Shelf.open();
      await shelf.write(shelf.page, leaves.first);
      for (final leaf in leaves.skip(1)) {
        await shelf.append(shelf.current, leaf);
      }
      for (final page in shelf.current.pages.reversed) {
        if (await shelf.thumbs.of(page, shelf.current.size) case final small?) peek.add(small);
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          journalPeekProvider.overrideWith((ref) async => peek),
          ...overrides,
        ],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: page,
          ),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await box.toImage(pixelRatio: size == _phone ? 2.75 : 2))
          .toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  for (final (size, before) in const [(_phone, ''), (_tablet, 'tablet-')]) {
    testWidgets('${before}a page being decorated', (tester) async {
      await shoot(tester, '${before}canvas', size, const CanvasPage(), leaves: [_page]);
    });

    testWidgets('${before}home, with both journals', (tester) async {
      // The photos come from a little server of our own.
      HttpOverrides.global = null;
      final server = (await tester.runAsync(() => HttpServer.bind('127.0.0.1', 0)))!;
      server.listen((asked) async {
        asked.response.add(File('$_photos${asked.uri.path}').readAsBytesSync());
        await asked.response.close();
      });
      String photo(int number) => 'http://127.0.0.1:${server.port}/$number.jpg';
      final unread = _Notifications();
      when(unread.notificationsUnreadCountRetrieve)
          .thenAnswer((_) async => UnreadCount.fromJson({'count': 0, 'modules': <Object>[]}));
      await shoot(
        tester,
        '${before}home',
        size,
        const AppHomePage(),
        leaves: [_second, _third, _page],
        overrides: [
          hasDigitalProvider.overrideWithValue(true),
          // Not the weeks in which the year is looked back on.
          todayProvider.overrideWithValue(DateTime(2026, 6, 14)),
          notificationsApiProvider.overrideWithValue(unread),
          homeProvider.overrideWith(
            (ref) async => Home(
              materials: const HomePart(count: 30, photos: []),
              tools: const HomePart(count: 12, photos: []),
              creations: HomePart(count: 31, photos: [for (var i = 1; i < 4; i++) photo(i)]),
              feedPhotos: [for (var i = 4; i < 7; i++) photo(i)],
              live: 0,
              liveNow: const [],
              replay: const [],
              beenLive: true,
              stats: const StatsSummary(
                minutes: 2120,
                spent: '470.50',
                currency: 'USD',
                creations: 31,
                favourites: [],
              ),
            ),
          ),
          myProfileProvider.overrideWith(
            (ref) async => profile(handle: 'maya.makes', name: 'Maya'),
          ),
        ],
      );
      await tester.runAsync(() => server.close(force: true));
    });
  }
}

class _Notifications extends Mock implements NotificationsClient {}

Tape _tape(String roll, Offset from, Offset to, {double width = 15}) =>
    Tape(id: 'tape$from', roll: roll, width: width, seed: 5, line: [from, to]);

Sticker _sticker(String picture, Offset at, double side, [double turn = 0]) => Sticker(
  id: 'sticker$at',
  picture: picture,
  pose: Pose(at, turn: turn),
  size: Size.square(side),
);

Words _words(String text, Offset at, double letters, Size size, {double turn = 0, Color? color}) =>
    Words(
      id: 'words$at',
      text: text,
      style: WordStyle(
        size: letters,
        color: color ?? const Color(0xFF2B211B),
        align: TextAlign.center,
      ),
      pose: Pose(at, turn: turn),
      size: size,
    );

/// Dabs of a sponge under it all.
Ink _dab(Color color, List<Offset> points) => Ink.drawn('dab$points', [
  Stroke(nib: Nib.sponge, color: color, size: 3, points: points, seed: 3),
]);

final _page = Leaf(
  things: [
    _dab(const Color(0xFFF2B7A6), const [Offset(24, 66), Offset(60, 72), Offset(94, 64)]),
    _dab(const Color(0xFFCFE0B4), const [Offset(66, 142), Offset(100, 148), Offset(126, 138)]),
    _tape('botanical/2', const Offset(-4, 20), const Offset(96, 13)),
    _tape('botanical/1', const Offset(58, 196), const Offset(152, 190)),
    _tape('cafe/0', const Offset(-4, 186), const Offset(66, 194)),
    _words('Sunday, slowly', const Offset(76, 42), 15, const Size(110, 20), turn: -0.04),
    _sticker('cafe/0', const Offset(38, 84), 46, -0.12),
    _sticker('botanical/1', const Offset(82, 76), 34, 0.1),
    _sticker('botanical/0', const Offset(116, 82), 30, 0.3),
    Frame(
      id: 'heart',
      form: FrameForm.heart,
      pose: const Pose(Offset(112, 112), turn: 0.18),
      size: const Size(22, 20),
      filled: const Color(0xFFD9574A),
    ),
    _words(
      'coffee, rain,\nand nowhere to be',
      const Offset(58, 128),
      11,
      const Size(96, 30),
      turn: 0.02,
      color: const Color(0xFF84492A),
    ),
    _sticker('night-sky/0', const Offset(24, 160), 22, -0.2),
    _sticker('sakura/0', const Offset(98, 160), 34, 0.1),
    _sticker('sakura/0', const Offset(126, 150), 24, -0.2),
  ],
);

final _second = Leaf(
  things: [
    _dab(const Color(0xFFBFD6EE), const [Offset(30, 60), Offset(74, 66), Offset(116, 58)]),
    _tape('night-sky/0', const Offset(-4, 16), const Offset(152, 22)),
    _words('Good night', const Offset(76, 48), 17, const Size(110, 22), turn: 0.03),
    _sticker('night-sky/0', const Offset(74, 100), 62, 0.1),
    _sticker('night-sky/0', const Offset(34, 150), 26, -0.3),
    _tape('night-sky/2', const Offset(40, 194), const Offset(152, 188)),
  ],
);

final _third = Leaf(
  things: [
    _dab(const Color(0xFFF6C6D3), const [Offset(30, 120), Offset(74, 128), Offset(116, 118)]),
    _tape('sakura/0', const Offset(-4, 190), const Offset(152, 184)),
    _sticker('sakura/0', const Offset(48, 70), 58, 0.2),
    _sticker('sakura/0', const Offset(108, 92), 40, -0.2),
    _words('spring', const Offset(76, 146), 20, const Size(110, 26), turn: -0.05),
  ],
);
