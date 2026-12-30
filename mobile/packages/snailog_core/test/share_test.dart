import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/live/presentation/creation_detail.dart';
import 'package:snailog_core/src/features/share/creation_share_page.dart';
import 'package:snailog_core/src/features/share/share_look.dart';
import 'package:snailog_core/src/features/share/share_page.dart';
import 'package:snailog_core/src/features/share/shared_picture.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/hobbies.dart';
import 'support/pictures.dart';

SharedPhoto photo(int n, {double ratio = 0.8}) =>
    (image: 'https://x.test/$n.jpg', thumbnail: 'https://x.test/$n.t', aspectRatio: ratio);

void main() {
  late List<Uint8List> shared;
  late List<String> names;
  late SharedPreferences preferences;

  setUp(() async {
    shared = [];
    names = [];
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(402, 874),
    double text = 1,
    bool dark = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          preferencesProvider.overrideWithValue(preferences),
          feedApiProvider.overrideWithValue(fakeFeed()),
          collectionApiProvider.overrideWithValue(emptyCollection()),
          sharePicturesProvider.overrideWithValue((files, _) async {
            shared.addAll([for (final file in files) file.bytes]);
            names.addAll([for (final file in files) file.name]);
          }),
          myProfileProvider.overrideWith((ref) async => profile()),
        ],
        child: MaterialApp(theme: dark ? AppTheme.dark() : AppTheme.light(), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> share(WidgetTester tester) => tester.runAsync(() async {
    final before = shared.length;
    await tester.tap(find.widgetWithText(FilledButton, 'Share'));
    for (var i = 0; i < 100 && shared.length == before; i++) {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  });

  List<(int, int)> sizes() => [
    for (final png in shared)
      (
        ByteData.sublistView(png, 16, 20).getUint32(0),
        ByteData.sublistView(png, 20, 24).getUint32(0),
      ),
  ];

  testWidgets('a creation is shared in the look they choose, which is remembered', (tester) async {
    await pump(
      tester,
      CreationSharePage(
        name: 'Tuesday night',
        photos: [photo(1), photo(2)],
        made: DateTime(2026, 8, 9),
        first: 1,
      ),
    );
    Matcher on() => isSemantics(isSelected: true);
    expect(find.text('Tuesday night'), findsOneWidget);
    expect(find.text('snailog journal · @ana'), findsOneWidget);
    expect(find.textContaining('Aug 9'), findsNothing);
    expect(find.bySemanticsLabel('Paper 1'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('Photo 2')), on());
    expect(tester.getSemantics(find.bySemanticsLabel('Photo 1')), isNot(on()));
    // Not made live: there's no video of it.
    expect(find.text('Video'), findsNothing);

    // An album says when, and has its own paper.
    await tester.tap(find.byKey(const Key('look-vintage')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aug 9'), findsOneWidget);
    expect(find.bySemanticsLabel('Paper 1').hitTestable(), findsNothing);
    expect(preferences.getString('share_look'), 'vintage');

    await withPictures(() async {
      await share(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Post'));
      await tester.pumpAndSettle();
      await share(tester);
    });
    expect(sizes(), [(1080, 1920), (1080, 1350)]);
    expect(names, ['snailog.png', 'snailog.png']);
  });

  testWidgets('several are slides, in the order they were chosen in', (tester) async {
    await pump(
      tester,
      CreationSharePage(name: 'Tuesday night', photos: [for (var i = 1; i < 4; i++) photo(i)]),
    );
    await tester.tap(find.bySemanticsLabel('Photo 3'));
    await tester.tap(find.bySemanticsLabel('Photo 2'));
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('Photo 3')).value, '2');
    // Off again, and the last one stays.
    await tester.tap(find.bySemanticsLabel('Photo 1'));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.bySemanticsLabel('Photo 3')).value, '1');
    await tester.fling(find.byType(SharedPicture).last, const Offset(200, 0), 900);
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    await withPictures(() async {
      await tester.runAsync(() async {
        await tester.tap(find.text('Share 2 pictures'));
        for (var i = 0; i < 200 && shared.isEmpty; i++) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
      });
    });
    await tester.pumpAndSettle();
    expect(names, ['snailog-1.png', 'snailog-2.png']);
    expect(sizes(), [(1080, 1920), (1080, 1920)]);
    expect(find.text('Share 2 pictures'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Photo 2'));
    await tester.tap(find.bySemanticsLabel('Photo 3'));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsWidgets);
    expect(tester.getSemantics(find.bySemanticsLabel('Photo 3')).value, '1');
  });

  testWidgets('of hundreds they are all found, and no more than fit in a post', (tester) async {
    int? filmed;
    await pump(
      tester,
      SharePage(
        name: 'Every day',
        first: 200,
        onVideo: (_, index) => filmed = index,
        aboutVideo: 'About it',
        items: [
          for (var i = 0; i < 365; i++)
            ShareItem(
              label: 'Page ${i + 1}',
              aspectRatio: 0.7,
              thumb: (_) => const ColoredBox(color: Color(0xFFFFFFFF)),
              picture: (_) => const NetworkImage('https://x.test/1.jpg'),
            ),
        ],
      ),
    );
    expect(find.bySemanticsLabel('Page 201').hitTestable(), findsOneWidget);
    expect(find.bySemanticsLabel('Page 1'), findsNothing);
    await tester.tap(find.bySemanticsLabel('All 365'));
    await tester.pumpAndSettle();
    expect(find.text('181–240').hitTestable(), findsOneWidget);
    expect(find.bySemanticsLabel('Page 201').hitTestable(), findsOneWidget);
    await tester.drag(find.byType(GridView), const Offset(0, 2000));
    await tester.pumpAndSettle();
    for (var i = 181; i < 192; i++) {
      await tester.tap(find.bySemanticsLabel('Page $i'));
      await tester.pump();
    }
    expect(find.text('Up to 10 at once.'), findsOneWidget);
    expect(find.text('Use 10'), findsOneWidget);
    await tester.ensureVisible(find.text('Chosen · 10'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chosen · 10'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(r'^Page \d+$')), findsNWidgets(10));
    await tester.tap(find.bySemanticsLabel('Page 201'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Page 201'), findsOneWidget);
    await tester.tap(find.text('Use 9'));
    await tester.pumpAndSettle();
    expect(find.text('Share 9 pictures'), findsOneWidget);
    expect(find.text('1 of 9'), findsOneWidget);
    expect(find.bySemanticsLabel('Page 181').hitTestable(), findsOneWidget);

    // What's below stays where it is, whatever it's shared as.
    final spot = tester.getTopLeft(find.byType(FilledButton));
    await tester.tap(find.text('Plain'));
    await tester.pumpAndSettle();
    expect(find.text('As it is, without a frame or words.'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(FilledButton)), spot);
    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();
    expect(find.text('About it'), findsOneWidget);
    expect(find.text('1 of 9'), findsNothing);
    expect(tester.getTopLeft(find.byType(FilledButton)), spot);
    await tester.tap(find.text('Make the video'));
    expect(filmed, 180);
  });

  testWidgets('without its photo nothing is shared, and they are told', (tester) async {
    await pump(
      tester,
      CreationSharePage(name: 'Tuesday night', photos: [photo(1)], made: DateTime(2026, 8, 9)),
    );
    final told = find.text('Couldn\'t share the picture. Try again.');
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Share'));
      for (var i = 0; i < 100 && told.evaluate().isEmpty; i++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    });
    expect(told, findsOneWidget);
    expect(shared, isEmpty);
    // It can be tried again, once that has been said.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 5));
    }
    expect(find.widgetWithText(FilledButton, 'Share').hitTestable(), findsOneWidget);
  });

  testWidgets('every look fits any photo, name, screen and text size', (tester) async {
    for (final look in ShareLook.values) {
      await preferences.setString('share_look', look.name);
      for (final (size, text) in [
        (const Size(320, 520), 1.6),
        (const Size(402, 874), 1.0),
        (const Size(844, 390), 1.0),
        (const Size(1200, 800), 1.0),
      ]) {
        for (final ratio in [0.3, 1.0, 3.0]) {
          await pump(
            tester,
            CreationSharePage(
              name: 'A very long name for a page that took all of the holidays to finish',
              photos: [photo(1, ratio: ratio)],
              made: DateTime(2026, 9, 30),
            ),
            size: size,
            text: text,
            dark: look == ShareLook.night,
          );
          await tester.ensureVisible(find.text('Post'));
          await tester.tap(find.text('Post'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '${look.name} $size $ratio');
        }
      }
    }
  });

  testWidgets('only the maker shares it as a picture', (tester) async {
    FeedItem item({required bool mine}) => FeedItem.fromJson({
      ...feedItemJson(),
      'mine': mine,
      'photo_count': 1,
      'photos': [
        {
          'image': 'https://x.test/1.jpg',
          'thumbnail': 'https://x.test/1.t',
          'aspect_ratio': 1,
          'caption': '',
        },
      ],
    });
    await pump(tester, CreationDetail(item: item(mine: false)));
    expect(find.byTooltip('Share'), findsNothing);
    await pump(tester, CreationDetail(item: item(mine: true)));
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(find.byType(CreationSharePage), findsOneWidget);
  });
}
