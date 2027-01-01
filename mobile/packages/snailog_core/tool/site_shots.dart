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
    show Home, HomePart, LiveSessionDetail, NotificationsClient, StatsSummary, UnreadCount;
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
import 'package:snailog_core/src/features/stats/recaps.dart' show todayProvider;
import 'package:snailog_core/src/theme/app_theme.dart';

import 'package:snailog_core/src/features/canvas/plan_rings.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/live/application/live_socket.dart';
import 'package:snailog_core/src/features/live/presentation/creation_viewer.dart';
import 'package:snailog_core/src/ui/packs/pack.dart';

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
    Future<void> Function(Shelf shelf)? also,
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
      if (leaves.isNotEmpty) await shelf.write(shelf.page, leaves.first);
      for (final leaf in leaves.skip(1)) {
        await shelf.append(shelf.current, leaf);
      }
      await also?.call(shelf);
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
        also: (shelf) => _plan(shelf, PlanEach.day, dateOf(DateTime.now())),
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

  for (final (name, leaf) in [('page-night', _second), ('page-spring', _third)]) {
    testWidgets('another page: $name', (tester) async {
      await shoot(tester, name, _phone, const CanvasPage(), leaves: [leaf]);
    });
  }

  testWidgets('a page on paper, live', (tester) async {
    HttpOverrides.global = null;
    final server = (await tester.runAsync(() => HttpServer.bind('127.0.0.1', 0)))!;
    server.listen((asked) async {
      asked.response.add(File('$_photos${asked.uri.path}').readAsBytesSync());
      await asked.response.close();
    });
    await shoot(
      tester,
      'paper',
      _phone,
      Scaffold(
        body: Dressed(
          pack: WashiPack.of('botanical'),
          child: PackGround(
            child: CreationViewer(
              session: _live((name) => 'http://127.0.0.1:${server.port}/$name.jpg'),
              watching: 12,
            ),
          ),
        ),
      ),
      overrides: [liveSocketProvider('l1').overrideWith(() => _Watching('l1'))],
    );
    await tester.runAsync(() => server.close(force: true));
  });

  // A Thursday in spring, whatever day it's made.
  final day = DateTime(2027, 4, 15);
  for (final (each, size, before) in [
    for (final each in PlanEach.values) (each, _phone, ''),
    (PlanEach.day, _tablet, 'tablet-'),
    (PlanEach.week, _tablet, 'tablet-'),
  ]) {
    testWidgets('${before}a planner with a ${each.name} on a page', (tester) async {
      await shoot(
        tester,
        '${before}planner-${each.name}',
        size,
        PlannerPage('plan', day: day),
        overrides: [planBellProvider.overrideWithValue(_Quiet())],
        also: (shelf) async {
          await _plan(shelf, each, day);
          final page = planPage('plan', each.startOf(day));
          final leaf = await shelf.read(page);
          await shelf.write(
            page,
            Leaf(things: [...leaf.things, if (each == PlanEach.day) ..._stuck], paper: leaf.paper),
          );
        },
      );
    });
  }
}

/// On the planner by hand.
final _stuck = [
  _sticker('cafe/0', const Offset(42, 70), 15, -0.15),
  _sticker('botanical/1', const Offset(128, 130), 27, 0.2),
  _sticker('botanical/0', const Offset(112, 144), 19, 0.5),
];

class _Quiet extends PlanBell {
  @override
  Future<void> open(ValueChanged<String> onTap) async {}
  @override
  Future<void> set(List<PlanRing> rings, {bool signedOut = false}) async {}
}

class _Watching extends LiveSocket {
  _Watching(super.sessionId);

  @override
  int build() => 12;
}

/// A session of a page on paper: [photo] gives the address of each of its photos.
LiveSessionDetail _live(String Function(String name) photo) {
  final now = DateTime.now();
  var number = 0;
  Map<String, Object?> moment(
    int ago, {
    String note = '',
    String? image,
    String? material,
    String kind = 'consumable',
    int? quantity,
  }) => {
    'id': 'm${number++}',
    'kind': material == null ? 'update' : 'material',
    'at': now.subtract(Duration(minutes: ago)).toIso8601String(),
    'note': note,
    'image': image == null ? null : photo(image),
    'thumbnail': image == null ? null : photo(image),
    'aspect_ratio': image == null ? null : 0.75,
    'video_ms': null,
    'video_heard': false,
    'video_going': false,
    'video_parts': <int>[],
    'material_name': material,
    'material_kind': material == null ? null : kind,
    'part_name': null,
    'quantity': quantity,
  };
  return LiveSessionDetail.fromJson({
    'id': 'l1',
    'author': {'handle': 'maya.makes', 'name': 'Maya', 'avatar': null},
    'creation_id': 'c1',
    'module': 'journaling',
    'name': 'Kebun Raya Bogor',
    'sensitive': false,
    'status': 'sticking down the last leaves',
    'started_at': now.subtract(const Duration(minutes: 24)).toIso8601String(),
    'ended_at': null,
    'finished': false,
    'is_live': true,
    'pack': 'botanical',
    'watching': 12,
    'mine': false,
    'cover': null,
    'photos': <String>[],
    'material_photos': <String>[],
    'materials_used': 3,
    'timeline': [
      moment(23, image: 'l0', note: 'First the paper'),
      moment(20, material: 'Leaf paper', quantity: 1),
      moment(17, image: 'l1', note: 'Washi on top'),
      moment(13, material: 'Green washi', quantity: 1),
      moment(9, note: 'Ink needs to dry'),
      moment(5, material: 'Botanical stickers', quantity: 2),
      moment(1, image: 'l2', note: 'One leaf, one flower'),
    ],
    'is_following': false,
    'live_bell': false,
    'visibility': 'public',
  });
}

/// A planner with a day, a week, a month or a year in it. The larger ones gather two others, with
/// a page for each day.
Future<void> _plan(Shelf shelf, PlanEach each, DateTime day) async {
  final book = Book(
    id: 'plan',
    name: 'My days',
    size: BookSize.a5,
    cover: const Cover(color: Color(0xFF84492A)),
    pages: [planPage('plan', each.startOf(day))],
  );
  final gathers = [
    if (each != PlanEach.day)
      for (final (id, name, main) in const [
        ('work', 'Studio', Color(0xFF14607C)),
        ('home', 'Home', Color(0xFFA63A5B)),
      ])
        Book(
          id: id,
          name: name,
          size: BookSize.a5,
          cover: Cover(color: main),
          pages: [planPage(id, day)],
        ),
  ];
  for (final one in gathers) {
    await shelf.addPlanner(one, const PlanLook().but(main: one.cover.color), day);
  }
  await shelf.addPlanner(
    book,
    const PlanLook().but(each: each, gathers: [for (final one in gathers) one.id]),
    day,
  );
  var number = 0;
  Future<void> on(
    DateTime day,
    PlanKind kind,
    String text, {
    int? at,
    int? place,
    bool done = false,
    bool bell = false,
    String planner = 'plan',
  }) => shelf.putEntry(
    PlanEntry(
      id: 'e${number++}',
      planner: planner,
      day: day,
      kind: kind,
      text: text,
      begins: at == null ? null : at * 60,
      place: place,
      done: done,
      remind: bell ? 10 : null,
    ),
  );
  if (each == PlanEach.day) {
    await on(day, PlanKind.plan, 'morning walk', at: 6);
    await on(day, PlanKind.plan, 'call the dentist', at: 9, bell: true);
    await on(day, PlanKind.plan, 'lunch with Sari', at: 12);
    await on(day, PlanKind.plan, 'pottery class', at: 16, bell: true);
    await on(day, PlanKind.task, 'order a birthday cake', place: 0, done: true);
    await on(day, PlanKind.task, 'water the plants', place: 1, done: true);
    await on(day, PlanKind.task, 'post the letters', place: 2);
    await on(day, PlanKind.task, 'new ink for the pen', place: 3);
    await on(day, PlanKind.note, 'Gift idea for mum: watercolours and a walk.', place: 0);
    for (final (i, habit) in shelf.plans.habitsOn('plan', day).indexed) {
      if ((day.day * 3 + i * 2) % 5 < 3) await shelf.keepHabit(book, day, habit.id, kept: true);
    }
    await shelf.feel(book, day, DayMood.happy);
    return;
  }
  final first = each.startOf(day);
  if (each == PlanEach.year) {
    for (final (month, text) in _wishes) {
      final its = DateTime(first.year, month);
      await on(its, PlanKind.task, text, place: text.length, done: month < 4);
    }
  }
  const moods = [DayMood.happy, DayMood.great, DayMood.fine, DayMood.happy, DayMood.low];
  final until = each.after(first);
  for (var one = first, i = 0; one.isBefore(until); one = dayAfter(one), i++) {
    final planner = gathers[i % 2];
    final (at, text) = _plans[i % _plans.length];
    await on(one, PlanKind.plan, text, at: at, planner: planner.id);
    if (i.isEven) {
      final (at, text) = _plans[(i + 3) % _plans.length];
      await on(one, PlanKind.plan, text, at: at + 8, planner: 'home');
    }
    await on(
      one,
      PlanKind.task,
      _tasks[i % _tasks.length],
      place: 0,
      done: one.isBefore(day),
      planner: gathers[(i + 1) % 2].id,
    );
    if (one.isAfter(day)) continue;
    for (final (at, from) in gathers.indexed) {
      if ((i + at) % 4 == 3) continue;
      await shelf.feel(from, one, moods[(one.day + at * 2) % 5]);
    }
    for (final (i, habit) in shelf.plans.habitsOn('work', one).indexed) {
      if ((one.day * 3 + i * 2) % 5 < 3) {
        await shelf.keepHabit(gathers.first, one, habit.id, kept: true);
      }
    }
  }
  if (each == PlanEach.week) {
    await on(first, PlanKind.note, 'Slow down on Sunday: soup, a book, no screens.', place: 0);
  }
  await shelf.renewStale();
}

/// For some month of the year.
const _wishes = [
  (1, 'new shelves'),
  (2, 'zine, number 3'),
  (4, 'book fair'),
  (4, 'paint the hall'),
  (6, 'two weeks by the sea'),
  (9, 'pottery course'),
  (11, 'make the cards'),
];

const _plans = [
  (8, 'market'),
  (9, 'yoga'),
  (7, 'run by the river'),
  (10, 'work on the zine'),
  (8, 'library'),
  (9, 'film night'),
  (11, 'brunch'),
  (8, 'dentist'),
  (10, 'tea with Lia'),
];
const _tasks = ['buy paper', 'post the letters', 'water plants', 'sort the washi', 'bake bread'];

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
