import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/small_pictures.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/author_page.dart';
import 'package:snailog_core/src/features/home/home_order.dart' show hasDigitalProvider;
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

class _Journal extends Mock implements JournalClient {}

Map<String, Object?> _made(
  String kind,
  String key, {
  bool usable = false,
  int? times,
  Map<String, Object?> look = const {'ratio': 1.0},
  List<String>? pictures,
}) => {
  'id': 'id-$key',
  'kind': kind,
  'key': key,
  'look': look,
  'pictures': [
    for (final name in pictures ?? [key])
      {'name': name, 'url': 'https://pictures.test/$name', 'size': 9},
  ],
  'usable': usable,
  'taken': false,
  'times': times,
};

const _look = {
  'color': 0xFFFFE5A6,
  'pictures': ['cat', 'shape/heart/ffd9574a'],
  'size': 0.8,
  'gap': 0.15,
  'lay': 'zigzag',
  'spots': [
    {'picture': 'cat', 'x': 1.0, 'y': 0.0, 'size': 0.8},
  ],
};

void main() {
  setUpAll(() async {
    registerFallbackValue(const TakeRequest(key: ''));
    registerFallbackValue(
      const ShowMadeRequest(kind: MadeKindEnum.sticker, key: '', usable: false),
    );
    for (final file in ['Caveat', 'PlusJakartaSans']) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(
        'packages/snailog_core/$file',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  late _Journal api;
  late List<Map<String, Object?>> things;
  late Uint8List png;
  final shot = GlobalKey();
  setUp(() {
    folder = Directory.systemTemp.createTempSync('made');
    api = _Journal();
    things = [];
  });
  tearDown(() {
    ownWashi.clear();
    othersWashi.clear();
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  Future<Uint8List> draw() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas
      ..drawCircle(const Offset(60, 60), 50, Paint()..color = const Color(0xFF3F7D58))
      ..drawCircle(const Offset(45, 45), 9, Paint()..color = const Color(0xFFFFFFFF));
    final image = await recorder.endRecording().toImage(120, 120);
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  /// Files and pictures take real time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> save(WidgetTester tester, String name) => tester.runAsync(() async {
    if (_shots.isEmpty) return;
    final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final png = await (await page.toImage(pixelRatio: 2))
        .toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });

  Future<void> open(WidgetTester tester, {required bool mine}) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async => png = await draw());
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    when(
      () => api.journalMadeRetrieve(
        handle: any(named: 'handle'),
        kind: any(named: 'kind'),
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
      ),
    ).thenAnswer((call) async {
      final some = call.namedArguments[#pageSize] as int? ?? 30;
      final kind = (call.namedArguments[#kind] as JournalMadeRetrieveKind?)?.toJson();
      final from = int.parse(call.namedArguments[#cursor] as String? ?? '0');
      final all = [...things.where((one) => kind == null || one['kind'] == kind)];
      return MadeThings.fromJson({
        'things': [...all.skip(from).take(some)],
        'next': all.length > from + some ? 'https://api.test/made/?cursor=${from + some}' : null,
        'counts': [
          for (final one in {for (final thing in things) thing['kind']})
            {'kind': one, 'count': things.where((thing) => thing['kind'] == one).length},
        ],
      });
    });
    when(() => api.journalMadeShownRetrieve()).thenAnswer(
      (_) async => ShownMadeThings.fromJson({
        'things': [
          for (final one in things)
            {
              'id': one['id'],
              'key': one['key'],
              'usable': one['usable'],
              'times': one['times'] ?? 0,
            },
        ],
      }),
    );
    final feed = fakeFeed();
    when(() => feed.feedAuthorsRetrieve(handle: any(named: 'handle'))).thenAnswer(
      (call) async => AuthorProfile.fromJson({
        'handle': call.namedArguments[#handle],
        'name': 'Budi',
        'avatar': null,
        'bio': '',
        'creations': 0,
        'follower_count': 1,
        'following_count': 0,
        'is_following': false,
        'live_bell': false,
        'pages': 0,
        'made': things.length,
        'drawer': 0,
        'drawer_tags': <Object>[],
        'favorites': <Object>[],
        'web_url': null,
      }),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            feedApiProvider.overrideWithValue(feed),
            myProfileProvider.overrideWith((ref) async => profile()),
            hasDigitalProvider.overrideWithValue(true),
            hasEverythingProvider.overrideWithValue(false),
            journalApiProvider.overrideWithValue(api),
            madePictureProvider.overrideWithValue((url) async => png),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: AuthorPage(handle: mine ? 'ana' : 'budi'),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('what someone else made is looked at, and taken along', (tester) async {
    things = [
      _made('washi', 'own_1', usable: true, look: _look, pictures: ['cat']),
      _made('stamp', 'stamp_1', look: const {}),
      _made('postage', 'post_1'),
      for (var i = 0; i < 4; i++) _made('sticker', 'cat$i', usable: i == 0),
    ];
    when(
      () => api.journalMadeTakeCreate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {});
    await open(tester, mine: false);
    expect(find.text('Handmade'), findsOneWidget);
    expect(find.text('Choose what to show'), findsNothing);
    await save(tester, 'm1');

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Ink stamp'));
    await settle(tester);
    expect(find.text('This one is only to look at.'), findsOneWidget);
    expect(find.text('Take it'), findsNothing);
    await tester.tapAt(const Offset(180, 30));
    await settle(tester);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Washi').last);
    await settle(tester);
    expect(find.text('Made by @budi'), findsOneWidget);
    await save(tester, 'm2');
    final shelf = (await tester.runAsync(Shelf.open))!;
    await tester.tap(find.text('Take it'));
    for (var i = 0; i < 4; i++) {
      await settle(tester);
    }
    expect(find.text('It’s in your collection.'), findsOneWidget);

    final sent =
        verify(
              () => api.journalMadeTakeCreate(
                id: 'id-own_1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as TakeRequest;
    final washi = shelf.washi.single;
    expect(washi.id, sent.key);
    expect(isTaken(washi.id), isTrue);
    // Its pictures have names of their own here; what comes with the app keeps its name.
    expect(isTaken(washi.pictures.first), isTrue);
    expect(washi.pictures.last, 'shape/heart/ffd9574a');
    expect(washi.spots.single.picture, washi.pictures.first);
    expect(shelf.stickerFile(washi.pictures.first).existsSync(), isTrue);
  });

  testWidgets('of my own I choose what’s seen, and what others may use', (tester) async {
    things = [_made('sticker', 'cat', times: 3, usable: true)];
    await open(tester, mine: true);
    expect(find.text('Made by me'), findsOneWidget);
    await save(tester, 'm3');
    await tester.tap(find.bySemanticsLabel('Sticker'));
    await settle(tester);
    expect(find.text('3 people took it.'), findsOneWidget);
    await save(tester, 'm4');
    when(() => api.journalMadeUpdate(body: any(named: 'body')))
        .thenAnswer((_) async => things = []);
    await tester.tap(find.text('Only for me'));
    await settle(tester);
    final hidden =
        verify(() => api.journalMadeUpdate(body: captureAny(named: 'body'))).captured.single
            as ShowMadeRequest;
    expect((hidden.key, hidden.usable), ('cat', null));
    expect(find.bySemanticsLabel('Sticker'), findsNothing);

    await tester.runAsync(() async {
      final shelf = await Shelf.open();
      await shelf.addSticker(png, 1);
      await shelf.addSticker(png, 1, postage: true);
      await shelf.addStamp(png);
      await shelf.addTaken('sticker', takenId('x'), {'ratio': 1.0}, {'x': png});
    });
    await tester.tap(find.text('Choose what to show'));
    await settle(tester);
    await settle(tester);
    // Not the one of someone else.
    expect(find.bySemanticsLabel('Sticker'), findsOneWidget);
    expect(find.bySemanticsLabel('Postage'), findsOneWidget);
    await save(tester, 'm5');
    when(() => api.journalMadeUpdate(body: any(named: 'body'))).thenAnswer((_) async {});
    await tester.tap(find.bySemanticsLabel('Postage'));
    await settle(tester);
    await tester.tap(find.text('Others may use it'));
    await settle(tester);
    final sent =
        verify(() => api.journalMadeUpdate(body: captureAny(named: 'body'))).captured.single
            as ShowMadeRequest;
    expect((sent.kind, sent.usable), (MadeKindEnum.postage, true));
    expect(sent.key, startsWith('post_'));
  });

  testWidgets('with hundreds of them they come a page at a time, kind by kind', (tester) async {
    things = [
      for (var i = 0; i < 200; i++) _made('sticker', 'cat$i'),
      for (var i = 0; i < 40; i++) _made('washi', 'own_$i', look: _look, pictures: ['cat']),
    ];
    await open(tester, mine: false);
    int asked() => verify(
      () => api.journalMadeRetrieve(
        handle: any(named: 'handle'),
        kind: any(named: 'kind'),
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
      ),
    ).callCount;
    expect(asked(), 1);
    expect(find.textContaining('240'), findsWidgets);
    await save(tester, 'm6');
    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await settle(tester);
    }
    expect(asked(), greaterThan(1));
    for (var i = 0; i < 8; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 1500));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle(tester);
    await tester.tap(find.textContaining('Washi').first);
    await settle(tester);
    expect(find.bySemanticsLabel('Sticker'), findsNothing);
    expect(find.bySemanticsLabel('Washi'), findsWidgets);
    await save(tester, 'm7');
  });

  testWidgets('hundreds of my own to choose from', (tester) async {
    await tester.runAsync(() async => png = await draw());
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      final shelf = await Shelf.open();
      for (var i = 0; i < 150; i++) {
        await shelf.addSticker(png, 1);
      }
      for (var i = 0; i < 30; i++) {
        await shelf.addStamp(png);
      }
    });
    await open(tester, mine: true);
    await tester.tap(find.textContaining('Made by me'));
    await settle(tester);
    await tester.tap(find.text('Choose what to show'));
    await settle(tester);
    await settle(tester);
    // Only what's in sight is there.
    expect(find.bySemanticsLabel('Sticker').evaluate().length, lessThan(60));
    await save(tester, 'm8');
    await tester.ensureVisible(find.textContaining('Stamps').first);
    await settle(tester);
    await tester.tap(find.textContaining('Stamps').first);
    await settle(tester);
    expect(find.bySemanticsLabel('Ink stamp'), findsWidgets);
    expect(find.bySemanticsLabel('Sticker'), findsNothing);
    await tester.ensureVisible(find.textContaining('On my profile'));
    await settle(tester);
    await tester.tap(find.textContaining('On my profile'));
    await settle(tester);
    expect(find.text('Nothing shared yet'), findsOneWidget);
  });

  test('small pictures: only the last ones looked at stay', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = await draw();
    var read = 0;
    final small = SmallPictures(
      (id) async {
        read++;
        return bytes;
      },
      longest: 40,
      most: 10,
    );
    Future<void> look(String id) async {
      small(id);
      for (var i = 0; i < 200 && small(id) == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    for (var i = 0; i < 30; i++) {
      await look('$i');
    }
    expect((small.count, read), (10, 30));
    expect(small('29')!.width, 40);
    await look('0');
    expect((small.count, read), (10, 31));
    small.dispose();
  });
}
