import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart' show Dio;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_api/api_v1.dart' show SnailogApiV1;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/film_page.dart';
import 'package:snailog_core/src/features/canvas/recording.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  late Directory folder;
  late List<MethodCall> told;
  late List<File> shared;
  final shot = GlobalKey();

  setUpAll(() async {
    for (final file in ['Caveat', 'PlusJakartaSans']) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(
        'packages/snailog_core/$file',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
  setUp(() {
    folder = Directory.systemTemp.createTempSync('film');
    told = [];
    shared = [];
  });
  tearDown(() {
    Recorder.clock = DateTime.now;
    folder.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// A page that took [steps] stickers, and the screen for its video.
  Future<void> open(WidgetTester tester, {required int steps, bool pro = false}) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => folder.path,
      )
      ..setMockMethodCallHandler(const MethodChannel('snailog/film'), (call) async {
        told.add(call);
        return null;
      });
    addTearDown(
      () => messenger.setMockMethodCallHandler(const MethodChannel('snailog/film'), null),
    );
    var now = DateTime(2026, 12, 28);
    Recorder.clock = () => now;
    final shelf = (await tester.runAsync(() async {
      final shelf = await Shelf.open(folder);
      final editor = CanvasEditor(shelf, pro: true)..roomIs(const Size(360, 440));
      await editor.load();
      for (var i = 0; i < steps; i++) {
        editor.addSticker(allStickers[i % 40], 1);
        now = now.add(const Duration(seconds: 1));
      }
      await editor.save();
      editor.dispose();
      await shelf.keeping;
      return shelf;
    }))!;
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            // Nothing answers: it's all on the phone.
            snailogApiProvider.overrideWithValue(SnailogApiV1(Dio())),
            hasEverythingProvider.overrideWithValue(pro),
            shareFilmProvider.overrideWithValue((film, from) async => shared.add(film)),
          ],
          child: MaterialApp(theme: AppTheme.light(), home: FilmPage(shelf, shelf.page)),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> save(WidgetTester tester, String name) => tester.runAsync(() async {
    if (_shots.isEmpty) return;
    final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final png = await (await page.toImage(pixelRatio: 2))
        .toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 900 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  testWidgets('the video is made on the phone and shared', (tester) async {
    await open(tester, steps: 12);
    expect(find.textContaining('That’s in PRO'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await save(tester, 'v1');
    await tester.tap(find.text('Make the video'));
    await until(tester, () => told.length > 40);
    await save(tester, 'v2');
    await until(tester, () => shared.isNotEmpty);

    expect((told.first.method, told.last.method), ('start', 'finish'));
    final start = told.first.arguments as Map<Object?, Object?>;
    expect((start['width'], start['height'], start['rate']), (720, 1280, 30));
    final pictures = [...told.where((call) => call.method == 'frame')];
    final again = told.where((call) => call.method == 'again').length;
    // Whole seconds; and a picture that's the same as before isn't drawn again.
    expect((pictures.length + again) % 30, 0);
    expect(again, greaterThan(60));
    for (final call in pictures) {
      expect(((call.arguments as Map)['pixels'] as Uint8List).length, 720 * 1280 * 4);
    }
    // The first is an empty page, the last isn't.
    expect(
      (pictures.first.arguments as Map)['pixels'],
      isNot((pictures.last.arguments as Map)['pixels']),
    );
    expect(shared.single.path, endsWith('snailog_film.mp4'));

    // It's there now: sharing it once more makes nothing.
    await settle(tester);
    told.clear();
    await tester.tap(find.text('Share'));
    await settle(tester);
    expect((told.length, shared.length), (0, 2));
  });

  testWidgets('a long one is 15 or 30 seconds, and can be stopped', (tester) async {
    await open(tester, steps: 90, pro: true);
    expect(find.textContaining('That’s in PRO'), findsNothing);
    expect(find.text('15 seconds'), findsOneWidget);
    await tester.tap(find.text('30 seconds'));
    await settle(tester);
    await save(tester, 'v3');
    await tester.tap(find.text('Make the video'));
    await until(tester, () => told.length > 10);
    await tester.tap(find.text('Cancel'));
    await until(tester, () => told.last.method == 'cancel');
    await settle(tester);
    expect(find.text('Make the video'), findsOneWidget);
    expect(shared, isEmpty);
  });

  testWidgets('leaving while it’s being made stops it', (tester) async {
    await open(tester, steps: 90);
    await tester.tap(find.text('Make the video'));
    await until(tester, () => told.length > 10);
    await tester.pumpWidget(const SizedBox());
    await until(tester, () => told.last.method == 'cancel');
    expect(tester.takeException(), isNull);
  });

  testWidgets('when the phone can’t make it, that’s said', (tester) async {
    await open(tester, steps: 6);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('snailog/film'),
      (call) async => throw PlatformException(code: 'failed'),
    );
    await tester.tap(find.text('Make the video'));
    await settle(tester);
    expect(find.text('The video couldn’t be made. Try again.'), findsOneWidget);
    expect(find.text('Make the video'), findsOneWidget);
  });
}
