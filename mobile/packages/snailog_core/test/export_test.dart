import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:mocktail/mocktail.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/book/book_file.dart';
import 'package:snailog_core/src/features/book/book_file_io.dart' as phone;
import 'package:snailog_core/src/features/book/book_maker.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart' show madePictureProvider;
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/export/everything.dart';
import 'package:snailog_core/src/features/export/export_page.dart';
import 'package:snailog_core/src/features/export/sheets.dart';
import 'package:snailog_core/src/features/export/zip.dart';
import 'package:snailog_core/src/features/home/home_order.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/shots.dart';

class _Export extends Mock implements ExportClient {}

DioException _noLine() =>
    DioException(requestOptions: RequestOptions(), type: DioExceptionType.connectionError);

DioException _said(int status) => DioException(
  requestOptions: RequestOptions(),
  type: DioExceptionType.badResponse,
  response: Response(requestOptions: RequestOptions(), statusCode: status),
);

/// What the server has: two parts of photos after the lists.
class _Server {
  final asked = <String?>[];
  final fetched = <String>[];

  /// What happens instead, for a photo.
  final wrong = <String, Object? Function()>{};
  Object? Function()? wrongPart;

  /// Waited for before anything's answered.
  Future<void>? gate;

  static ExportFile _photo(int n) =>
      ExportFile(path: 'photos/Page/00$n-abc$n.jpg', url: 'https://storage.test/$n');

  Future<ExportPart> ask(String? after) async {
    await gate;
    if (wrongPart?.call() case final error?) throw error;
    asked.add(after);
    ExportPart part(
      String table,
      List<String> columns,
      List<List<String>> rows,
      String? next, {
      List<ExportFile> files = const [],
    }) => ExportPart(
      table: table,
      columns: columns,
      rows: rows,
      files: files,
      next: next,
      total: after == null ? 6 : null,
    );
    return switch (after) {
      null => part(
        'materials',
        ['name', 'kind', 'added'],
        [
          ['Washi, "gold"', 'consumable', '2026-12-29T03:04:05Z'],
          ['=1+1', 'durable', ''],
        ],
        'photos.',
      ),
      'photos.' => part(
        'photos',
        ['item', 'file'],
        [
          for (var n = 1; n <= 3; n++) ['Page', _photo(n).path],
        ],
        'photos.3',
        files: [for (var n = 1; n <= 3; n++) _photo(n)],
      ),
      'photos.3' => part(
        'photos',
        ['item', 'file'],
        [
          ['Page', _photo(4).path],
        ],
        null,
        files: [_photo(4)],
      ),
      _ => throw StateError(after),
    };
  }

  Future<Uint8List> photo(String url) async {
    final n = url.split('/').last;
    if (wrong[n]?.call() case final error?) throw error;
    fetched.add(n);
    return Uint8List.fromList(utf8.encode('photo $n'));
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadLetters);
  late Directory folder;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('export');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
  });
  tearDown(() async {
    appLanguage = AppLanguage.english;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  /// What's in a ZIP, as another program finds it: it's looked through for mistakes as well.
  Map<String, List<int>> unzipped(String path) {
    final test = Process.runSync('unzip', ['-t', path]);
    expect(test.exitCode, 0, reason: '${test.stdout}${test.stderr}');
    final to = Directory('${folder.path}/out${DateTime.now().microsecondsSinceEpoch}')
      ..createSync();
    // The names are said in UTF-8.
    Process.runSync('unzip', ['-q', '-o', path, '-d', to.path], environment: {'LC_ALL': 'C.UTF-8'});
    return {
      for (final one in to.listSync(recursive: true))
        if (one is File) one.path.substring(to.path.length + 1): one.readAsBytesSync(),
    };
  }

  test('a ZIP that other programs can read, also a very large one', () async {
    for (final most in [0xFFFFFFFF, 40]) {
      final out = BytesBuilder();
      final zip = StoredZip(out.add, most: most)
        ..add('lists.csv', utf8.encode('a,b\r\n1,2\r\n'))
        ..add('photos/Page/001.jpg', Uint8List.fromList(List.generate(5000, (i) => i % 251)))
        ..add('empty.txt', Uint8List(0))
        ..finish();
      expect(zip, isNotNull);
      final file = File('${folder.path}/$most.zip')..writeAsBytesSync(out.toBytes());
      final all = unzipped(file.path);
      expect(all.keys, unorderedEquals(['lists.csv', 'photos/Page/001.jpg', 'empty.txt']));
      expect(utf8.decode(all['lists.csv']!), 'a,b\r\n1,2\r\n');
      expect(all['photos/Page/001.jpg'], List.generate(5000, (i) => i % 251));
      // Where the places are written down in the newer way.
      final text = latin1.decode(out.toBytes());
      expect(text.contains('PK\x06\x06'), most == 40);
    }
    expect(crc32(utf8.encode('123456789')), 0xCBF43926);
  });

  test('a sheet is in the language of the app, and never a formula', () {
    // So that Excel knows it's UTF-8.
    expect(Sheet('x', ['name']).bytes.take(3), [0xEF, 0xBB, 0xBF]);
    String sheet() => utf8.decode(
      (Sheet('materials', ['name', 'kind', 'buy_again', 'added', 'new_one'])
            ..add(['Washi, "gold"', 'consumable', 'yes', '2026-12-29T03:04:05Z', '=SUM(A1)'])
            ..add(['Pen\nblue', 'durable', 'no', '', '-3']))
          .bytes,
    );
    final at = DateTime.utc(2026, 12, 29, 3, 4).toLocal().toIso8601String().substring(0, 16);
    expect(
      sheet(),
      'Name,Kind,On the wishlist,Added,New one\r\n'
      '"Washi, ""gold""",Material,Yes,${at.replaceFirst('T', ' ')},\'=SUM(A1)\r\n'
      '"Pen\nblue",Tool,No,,-3\r\n',
    );
    appLanguage = AppLanguage.indonesian;
    expect(sheet(), startsWith('Nama,Jenis,'));
    expect(sheet(), contains(',Ya,'));
  });

  group('everything', () {
    late _Server server;
    late List<Gathered> told;
    setUp(() {
      server = _Server();
      told = [];
    });

    Everything all({
      Future<Shelf> Function()? journals,
      Future<BookFile> Function(String name)? open,
    }) => Everything(
      ask: server.ask,
      photo: server.photo,
      open: open ?? phone.openBookFile,
      onGathered: told.add,
      journals: journals,
      patience: const [Duration.zero],
    );

    test('lists and photos, and how far it is', () async {
      final file = await all().run();
      final files = unzipped(file!.path);
      expect(
        files.keys,
        unorderedEquals([
          'materials.csv',
          'photos.csv',
          'README.txt',
          for (var n = 1; n <= 4; n++) 'photos/Page/00$n-abc$n.jpg',
        ]),
      );
      expect(utf8.decode(files['photos/Page/003-abc3.jpg']!), 'photo 3');
      expect(utf8.decode(files['photos.csv']!).trim().split('\r\n'), hasLength(5));
      expect(utf8.decode(files['README.txt']!), isNot(contains('couldn’t')));
      expect(file.mimeType, 'application/zip');
      expect(server.asked, [null, 'photos.', 'photos.3']);

      // Never back, and it's told which photo it is.
      final parts = [for (final so in told) so.part];
      expect(parts, [...parts]..sort());
      expect(parts.last, lessThan(1));
      expect(told.first.what, Gathering.lists);
      final photos = [
        for (final so in told)
          if (so.what == Gathering.photos) (so.at, so.of),
      ];
      expect(photos.first, (0, 4));
      expect(photos.last, (4, 4));
    });

    test('without a connection it stops, and goes on from there', () async {
      final one = all();
      server.wrong['3'] = _noLine;
      await expectLater(one.run(), throwsA(isA<DioException>()));
      server.wrongPart = _noLine;
      await expectLater(one.run(), throwsA(isA<DioException>()));
      server.wrongPart = null;
      server.wrong.clear();
      final files = unzipped((await one.run())!.path);
      expect(files.keys.where((name) => name.endsWith('.jpg')), hasLength(4));
      expect(utf8.decode(files['photos.csv']!).trim().split('\r\n'), hasLength(5));
      expect(server.fetched..sort(), ['1', '2', '3', '4']); // each once
      expect(one.missing, isEmpty);
    });

    test('a photo that’s gone is said, and one that’s broken doesn’t hold up the rest', () async {
      final one = all();
      server.wrong['2'] = () => _said(404);
      server.wrong['4'] = () => _said(500);
      await expectLater(one.run(), throwsA(isA<DioException>()));
      final files = unzipped((await one.run())!.path);
      expect(one.missing, ['photos/Page/002-abc2.jpg', 'photos/Page/004-abc4.jpg']);
      expect(files.keys.where((name) => name.endsWith('.jpg')), hasLength(2));
      final about = utf8.decode(files['README.txt']!);
      expect(about, contains('These couldn’t be fetched:\r\nphotos/Page/002-abc2.jpg'));
    });

    test('a full phone: from the beginning the next time, and nothing is left behind', () async {
      var full = true;
      final opened = <_Kept>[];
      final one = all(
        open: (name) async {
          final file = _Kept(full: full);
          opened.add(file);
          return file;
        },
      );
      await expectLater(one.run(), throwsA(isA<FileSystemException>()));
      expect(opened.single.discarded, isTrue);
      full = false;
      expect(await one.run(), isNotNull);
      expect(opened, hasLength(2));
      expect(opened.last.discarded, isFalse);
      expect(server.fetched.where((n) => n == '1'), hasLength(2));
    });

    test('stopped in the middle it gives nothing', () async {
      late _Kept file;
      late final Everything one;
      one = all(open: (name) async => file = _Kept());
      server.wrong['2'] = () {
        one.stop();
        return null;
      };
      expect(await one.run(), isNull);
      expect(file.discarded, isTrue);
      expect(file.finished, isFalse);
    });

    test('one that’s stopped late leaves the next one alone', () async {
      final first = await phone.openBookFile('snailog.zip')
        ..add(Uint8List(3));
      final second = await phone.openBookFile('snailog.zip')
        ..add(utf8.encode('second'));
      await first.discard();
      expect(await (await second.finish()).readAsString(), 'second');
    });

    test('digital journals too: covers, pages with something on them, and own things', () async {
      final shelf = await Shelf.open(Directory('${folder.path}/shelf'));
      final book = shelf.current;
      final png = img.encodePng(img.Image(width: 8, height: 8));
      Words words(String text) => Words(
        id: 'w',
        text: text,
        style: const WordStyle(font: 'Caveat'),
        pose: const Pose(Offset(70, 100)),
        size: const Size(60, 20),
      );
      await shelf.write(book.pages.first, Leaf(things: [words('Dear diary')]));
      await shelf.append(book, const Leaf());
      final third = await shelf.append(book, Leaf(things: [words('Page three')]));
      await shelf.addSticker(png, 1);
      await shelf.addStamp(png);

      final one = all(journals: () async => shelf);
      final files = unzipped((await one.run())!.path);
      final name = book.name;
      expect(
        files.keys.where((path) => !path.startsWith('photos')),
        unorderedEquals([
          'materials.csv',
          'README.txt',
          'journals.csv',
          'journals/$name/000.jpg',
          'journals/$name/001.jpg',
          'journals/$name/003.jpg', // the second is empty
          'made/stickers/001.png',
          'made/stamps/001.png',
        ]),
      );
      final page = img.decodeJpg(Uint8List.fromList(files['journals/$name/003.jpg']!))!;
      expect((page.width, page.height), (1503, 2133));
      final rows = utf8.decode(files['journals.csv']!).trim().split('\r\n');
      expect(rows, hasLength(4));
      expect(rows[2], matches(r',1,,\d{4}-\d\d-\d\d,,Dear diary,journals/'));
      expect(files['made/stickers/001.png'], png);
      expect(told.last.what, Gathering.pages);
      expect((told.last.at, told.last.of), (book.pages.length, book.pages.length + 1));
      expect(shelf.current.pages, contains(third));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('planners: habits and moods with the one they’re of', () async {
      final shelf = await Shelf.open(Directory('${folder.path}/shelf'));
      final day = DateTime(2027, 1, 6);
      for (final name in ['Hobby', 'Work', 'Old']) {
        final book = Book(
          id: name,
          name: name,
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFFC9654F)),
          pages: [planPage(name, day)],
        );
        await shelf.addPlanner(book, const PlanLook(), day);
        await shelf.feel(book, day, name == 'Hobby' ? DayMood.happy : DayMood.low);
        if (name == 'Old') await shelf.throwBook(book);
      }
      await shelf.keepHabit(shelf.bookById('Hobby')!, day, 'habit_read', kept: true);
      final files = unzipped((await all(journals: () async => shelf).run())!.path);
      final rows = utf8.decode(files['planner.csv']!).trim().split('\r\n').skip(1);
      expect(
        rows,
        unorderedEquals([
          'Hobby,2027-01-06,Habits,Read,,,,,Yes',
          'Hobby,2027-01-06,Mood,${moodName(DayMood.happy)},,,,,',
          'Work,2027-01-06,Mood,${moodName(DayMood.low)},,,,,',
        ]),
      );
    });
  });

  group('the page', () {
    late _Server server;
    late List<(XFile, String)> shared;
    setUp(() {
      server = _Server();
      shared = [];
    });

    Future<void> open(WidgetTester tester, {double text = 1}) async {
      tester.view
        ..physicalSize = const Size(720, 1560)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final export = _Export();
      when(() => export.exportRetrieve(after: any(named: 'after')))
          .thenAnswer((asked) => server.ask(asked.namedArguments[#after] as String?));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            exportApiProvider.overrideWithValue(export),
            hasDigitalProvider.overrideWithValue(false),
            madePictureProvider.overrideWithValue(server.photo),
            openBookFileProvider.overrideWithValue((name) async => _Kept()),
            shareBookProvider.overrideWithValue((file, name, _) async => shared.add((file, name))),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: GoRouter(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (context, _) => TextButton(
                    onPressed: () => context.push(Routes.export),
                    child: const Text('open'),
                  ),
                ),
                GoRoute(path: Routes.export, builder: (_, _) => const ExportPage()),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await shot(tester, 'export_$text');
    }

    testWidgets('makes the file and hands it over', (tester) async {
      await open(tester);
      await tester.tap(find.text('Make the file'));
      await tester.pumpAndSettle();
      final (file, name) = shared.single;
      expect(name, matches(r'^snailog-\d{4}-\d\d-\d\d\.zip$'));
      expect(await tester.runAsync(file.length), greaterThan(300));
      expect(find.textContaining(' KB'), findsOneWidget);
      await shot(tester, 'export_done');
      expect(find.textContaining('README'), findsNothing);
      await tester.tap(find.text('Save or share'));
      await tester.pumpAndSettle();
      expect(shared, hasLength(2));
    });

    testWidgets('without a connection it says so, and goes on after that', (tester) async {
      await open(tester, text: 1.6);
      server.wrong['4'] = _noLine;
      await tester.scrollUntilVisible(find.text('Make the file'), 120);
      await tester.tap(find.text('Make the file'));
      await tester.pump();
      // It tries twice more by itself.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('Photo 4 of 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Continue'), 120);
      expect(find.textContaining('No connection'), findsOneWidget);
      await shot(tester, 'export_failed');
      server.wrong
        ..clear()
        ..['4'] = () => _said(404);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(shared, hasLength(1));
      expect(find.textContaining('Not everything could be fetched: 1'), findsOneWidget);
      expect(server.fetched..sort(), ['1', '2', '3']);
    });

    testWidgets('it can be stopped, and begun again; leaving stops it too', (tester) async {
      await open(tester);
      server.wrong['4'] = _noLine;
      await tester.tap(find.text('Make the file'));
      await tester.pump();
      await tester.tap(find.text('Stop'));
      await tester.pump(const Duration(seconds: 5));
      server.wrong.clear();
      expect(find.text('Make the file'), findsOneWidget);
      final gate = Completer<void>();
      server.gate = gate.future;
      await tester.tap(find.text('Make the file'));
      await tester.pump();
      expect(find.text('Keep snailog open until it’s done.'), findsOneWidget);
      await shot(tester, 'export_making');
      await tester.pageBack();
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();
      expect(shared, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}

/// In memory, or on a phone with no room left.
class _Kept implements BookFile {
  _Kept({this.full = false});

  final bool full;
  final bytes = BytesBuilder();
  bool discarded = false, finished = false;

  @override
  void add(Uint8List more) => bytes.add(more);
  @override
  Future<void> settle() async {
    if (full) throw const FileSystemException('No space left on device');
  }

  @override
  Future<XFile> finish() async {
    finished = true;
    return XFile.fromData(bytes.toBytes(), name: 'snailog.zip', length: bytes.length);
  }

  @override
  Future<void> discard() async => discarded = true;
}
