import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/canvas/used.dart';
import 'package:snailog_core/src/features/canvas/used_view.dart';
import 'package:snailog_core/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/features/profile/presentation/profile_edit_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';

class _Actions extends Fake implements FeedActions {
  final List<String> faces = [];
  @override
  Future<void> setAvatar(XFile file) async => faces.add(file.path);
}

/// Photos the phone doesn't give, or that can't be read.
void main() {
  const camera = MethodChannel('plugins.flutter.io/image_picker');

  /// What the phone answers when it's asked for a photo.
  void phone(WidgetTester tester, Future<Object?> Function(MethodCall call) answer) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(camera, answer);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(camera, null));
  }

  testWidgets('a camera that says no: they are told what to do', (tester) async {
    var says = 'camera_access_denied';
    XFile? got;
    phone(tester, (_) => throw PlatformException(code: says));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => got = await photoFrom(context, ImageSource.camera),
              child: const Text('Photo'),
            ),
          ),
        ),
      ),
    );
    Future<void> ask() async {
      await tester.tap(find.text('Photo'));
      await tester.pumpAndSettle();
    }

    await ask();
    expect(find.text('Allow the camera for this app to take a photo.'), findsOneWidget);
    expect(got, isNull);
    says = 'no_available_camera';
    await tester.pumpAndSettle(const Duration(seconds: 6));
    await ask();
    expect(find.text('The camera isn’t available here.'), findsOneWidget);
    // Tapped twice: the first one is on, so there's nothing to say.
    says = 'already_active';
    await tester.pumpAndSettle(const Duration(seconds: 6));
    await ask();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a photo of oneself: from the camera at the front, or from the library', (
    tester,
  ) async {
    final asked = <Map<Object?, Object?>>[];
    String? taken = '/taken.jpg';
    phone(tester, (call) async {
      if (call.method != 'pickImage') return null;
      asked.add(call.arguments as Map<Object?, Object?>);
      return taken;
    });
    final actions = _Actions();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myProfileProvider.overrideWith((ref) async => profile()),
          feedActionsProvider.overrideWithValue(actions),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const ProfileEditPage()),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> pick(String from) async {
      await tester.tap(find.text('Change photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(from));
      await tester.pumpAndSettle();
    }

    await pick('Take a photo');
    await pick('Choose from library');
    expect(
      [for (final one in asked) one['source']],
      [ImageSource.camera.index, ImageSource.gallery.index],
    );
    expect(asked.first['cameraDevice'], CameraDevice.front.index);
    expect(asked.first['maxWidth'], 1200);
    expect(actions.faces, ['/taken.jpg', '/taken.jpg']);
    // Thought better of it: the photo stays as it was.
    taken = null;
    await pick('Take a photo');
    expect(actions.faces, hasLength(2));
  });

  testWidgets('a photo that can’t be read is no photo, on a page or in the collection', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final folder = Directory.systemTemp.createTempSync('photos');
    addTearDown(() => folder.deleteSync(recursive: true));
    final torn = File('${folder.path}/torn.jpg')..writeAsBytesSync([1, 2, 3, 4, 5, 6, 7, 8]);
    phone(tester, (_) async => torn.path);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    Future<void> settle([int times = 10]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    Widget app(Widget home) => ProviderScope(
      overrides: [hasEverythingProvider.overrideWithValue(false)],
      child: MaterialApp(theme: AppTheme.light(), home: home),
    );
    await tester.pumpWidget(app(const CollectionThingsPage(kind: OwnKind.stickers)));
    for (var i = 0; i < 30 && find.text('Make from a photo').evaluate().isEmpty; i++) {
      await settle(1);
    }
    await tester.tap(find.text('Make from a photo'));
    await settle();
    await tester.tap(find.text('Choose from library'));
    await settle();
    expect(find.text('This photo can’t be opened.'), findsOneWidget);
    expect(find.byType(CollectionThingsPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle();

    await tester.pumpWidget(app(const CanvasPage()));
    for (var i = 0; i < 40 && find.text('Stickers').evaluate().isEmpty; i++) {
      await settle(1);
    }
    final canvas = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    final editor = canvas.editorForTest as CanvasEditor;
    await tester.tap(find.text('Stickers'));
    await settle();
    await tester.tap(find.bySemanticsLabel('Put a photo on the page'));
    await settle();
    await tester.tap(find.text('Choose from library'));
    await settle(20);
    expect(editor.things, isEmpty);
    expect(find.text('This photo can’t be opened.'), findsOneWidget);
    // And nothing of it stays on the phone.
    expect(
      Directory('${folder.path}/journal_canvas')
          .listSync()
          .where((file) => file.path.contains('photo_')),
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  testWidgets('forty photos on one page still fit in the memory', (tester) async {
    await tester.runAsync(() async {
      final folder = Directory.systemTemp.createTempSync('photos');
      addTearDown(() => folder.deleteSync(recursive: true));
      final shelf = await Shelf.open(folder);
      final jpeg = img.encodeJpg(img.Image(width: 1500, height: 1000));
      final ids = [for (var i = 0; i < 40; i++) await shelf.addPhoto(jpeg)];
      final editor = CanvasEditor(shelf, pro: false)..roomIs(const Size(360, 440));
      await editor.load();
      Photo photo(String id) =>
          Photo(id: id, picture: id, pose: const Pose(Offset(60, 60)), size: const Size(60, 40));
      Iterable<int> wide() => [for (final id in ids) ?editor.picture(id)?.width];

      editor.things = [photo(ids.first)];
      expect((await editor.pictureOf(ids.first))!.width, 1400, reason: 'as sharp as can be');
      editor.things = [for (final id in ids) photo(id)];
      for (var i = 0; i < 200 && !(wide().length == 40 && wide().every((one) => one < 700)); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      // The one that was there first as well.
      expect(wide(), hasLength(40));
      expect(wide().every((one) => one >= 600 && one < 700), isTrue);
      await editor.save();
      editor.dispose();
    });
  });

  testWidgets('what hundreds of things look like is drawn some at a time', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late final ui.Image picture;
    await tester.runAsync(() async => picture = await createTestImage(width: 8, height: 5));
    addTearDown(picture.dispose);
    final asked = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: UsedSheet(
            title: 'Trips',
            rows: [
              for (var n = 0; n < 300; n++)
                (kind: UsedKind.sticker, id: '$n', amount: 1, name: 'Sticker $n'),
            ],
            draw: (from, count) async {
              asked.add((from, count));
              if (from == 40) throw StateError('one that can’t be drawn');
              return picture.clone();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sticker 0'), findsOneWidget);
    expect(find.text('Sticker 299'), findsNothing);
    expect(asked.first, (0, 40));
    expect(asked.length, lessThan(4));
    // The sum is of all of them.
    expect(find.text('300×'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Sticker 299'), 900);
    await tester.pumpAndSettle();
    expect(asked.toSet(), {for (var from = 0; from < 280; from += 40) (from, 40), (280, 20)});
    expect(asked, hasLength(8)); // each once
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
