import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/coming_back.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart';
import 'package:snailog_core/src/features/canvas/recall.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/edit_item_page.dart';
import 'package:snailog_core/src/features/collection/presentation/item_form_page.dart';
import 'package:snailog_core/src/features/collection/presentation/item_photos.dart';
import 'package:snailog_core/src/features/collection/presentation/tabs.dart';
import 'package:snailog_core/src/features/home/home_order.dart' show hasDigitalProvider;
import 'package:snailog_core/src/features/live/presentation/creation_detail.dart';
import 'package:snailog_core/src/features/modules/hobbies.dart' show hobbyProvider;
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/features/share/share_page.dart';
import 'package:snailog_core/src/i18n/dates.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/net_picture.dart';

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/hobbies.dart';
import 'support/pictures.dart';
import 'support/shots.dart';

class _Bell extends PlanBell {
  int asked = 0;
  List<PlanRing> rings = const [];
  @override
  Future<void> open(ValueChanged<String> onTap) async {}
  @override
  Future<void> set(List<PlanRing> rings, {bool signedOut = false}) async => this.rings = rings;
  @override
  Future<bool> ask() async => ++asked > 0;
  @override
  Future<bool> isExact() async => true;
}

class _Uploader implements PhotoUploader {
  @override
  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) async =>
      PreparedPhoto(photo: file, thumbnail: file);

  @override
  Future<String> send(PreparedPhoto photo, {void Function(double)? onProgress}) async => 'token';
}

/// "Take me back here" for journals on paper: from their own pages, back on their day, and
/// answered with a new one.
void main() {
  setUpAll(() {
    registerFallbackValue(const ItemCreateRequest(name: '', kind: KindEnum.creation));
    registerFallbackValue(const PhotoCreateRequest(photo: ''));
    return loadLetters(always: true);
  });

  late Directory folder;
  late _Bell bell;
  late Shelf shelf;
  late MockCollectionClient api;
  late Map<String, Map<String, Object?>> made;
  late Uint8List photo;
  late ProviderContainer app;
  late GoRouter router;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('paper');
    bell = _Bell();
    made = {};
  });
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

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final lastYear = monthsAfter(yesterday, -12);

  String idOf(int number) => '01900000-0000-7000-8000-${'$number'.padLeft(12, '0')}';

  Map<String, Object?> journal(
    int number, {
    String name = 'Hujan di Café Laut',
    DateTime? day,
    int photos = 1,
    bool sensitive = false,
  }) {
    final at = (day ?? lastYear).add(const Duration(hours: 12)).toUtc().toIso8601String();
    return {
      ...detailJson(
        itemJson(
          id: idOf(number),
          kind: 'creation',
          name: name,
          extra: {
            'published_at': at,
            'created_at': at,
            'sensitive': sensitive,
            if (photos > 0) ...{'cover_photo': 'https://p/$number', 'cover_aspect_ratio': 0.8},
          },
        ),
      ),
      'photos': [
        for (var i = 0; i < photos; i++)
          {
            'id': idOf(1000 * number + i),
            'image': 'https://p/$number',
            'thumbnail': 'https://p/$number',
            'aspect_ratio': 0.8,
            'caption': '',
            'position': i,
            'created_at': at,
          },
      ],
    };
  }

  /// A page with washi and lines of writing, as if it was taken with the camera.
  Future<Uint8List> picture() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawRect(const Rect.fromLTWH(0, 0, 320, 400), Paint()..color = const Color(0xFFF3E3C8))
      ..drawRect(const Rect.fromLTWH(20, 30, 200, 26), Paint()..color = const Color(0xFF8FC7E0))
      ..drawCircle(const Offset(230, 150), 60, Paint()..color = const Color(0xFFF28B7D));
    for (var i = 0; i < 6; i++) {
      canvas.drawLine(
        Offset(30, 250.0 + i * 20),
        Offset(200.0 + i * 13 % 90, 250.0 + i * 20),
        Paint()
          ..color = const Color(0xFF5B463A)
          ..strokeWidth = 4,
      );
    }
    final image = await recorder.endRecording().toImage(320, 400);
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  Future<void> settle(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> until(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 200 && what.evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    expect(what, findsWidgets);
    await settle(tester, 3);
  }

  Future<void> becomes(WidgetTester tester, Object? Function() what, Object? wanted) async {
    for (var i = 0; i < 200 && what() != wanted; i++) {
      await settle(tester, 1);
    }
    expect(what(), wanted);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 200 && what.hitTestable().evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    await tester.tap(what.hitTestable().first);
    await settle(tester);
  }

  Future<void> save(WidgetTester tester, String name) async {
    if (shots.isEmpty) return;
    await settle(tester, 14);
    await shot(tester, name);
  }

  Future<void> begin(
    WidgetTester tester,
    String first, {
    double text = 1,
    Size size = const Size(360, 800),
    ThemeData? theme,
    Future<void> Function()? before,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    api = emptyCollection(items: [...made.values]);
    when(() => api.collectionItemsRetrieve(id: any(named: 'id'))).thenAnswer((call) async {
      final id = call.namedArguments[#id] as String;
      if (made[id] case final json?) return ItemDetail.fromJson(json);
      final asked = RequestOptions(path: '/$id');
      throw DioException(
        requestOptions: asked,
        response: Response<void>(requestOptions: asked, statusCode: 404),
      );
    });
    when(
      () => api.collectionItemsCreate(
        body: any(named: 'body'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((call) async {
      final asked = call.namedArguments[#body] as ItemCreateRequest;
      final json = journal(77, name: asked.name, day: today);
      made[idOf(77)] = json;
      return ItemDetail.fromJson(json);
    });
    when(
      () => api.collectionItemsPhotosCreate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async =>
          Photo.fromJson((made[idOf(77)]!['photos']! as List).first as Map<String, Object?>),
    );
    await tester.runAsync(() async {
      photo = await picture();
      shelf = await Shelf.open();
      await before?.call();
    });
    router = GoRouter(
      initialLocation: first,
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('home')),
        ),
        GoRoute(path: '/me', builder: (_, _) => const MeTab()),
        GoRoute(
          path: '/items/new/:kind',
          builder: (_, state) => ItemFormPage.create(
            kind: KindEnum.creation,
            answers: state.uri.queryParameters['answers'],
          ),
        ),
        GoRoute(
          path: '/items/:id',
          builder: (_, state) => Scaffold(body: Text('journal ${state.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/edit/:id',
          builder: (_, state) => ItemFormPage.edit(itemId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/seen/:id',
          builder: (_, state) {
            final ItemDetail(:id, :name, :publishedAt, :photos) = ItemDetail.fromJson(
              made[state.pathParameters['id']]!,
            );
            return CreationDetail(
              item: FeedItem.fromJson({
                ...feedItemJson(id: id, name: name),
                'mine': true,
                'published_at': publishedAt!.toIso8601String(),
                'photos': [for (final photo in photos) photo.toJson()],
              }),
            );
          },
        ),
        GoRoute(path: '/canvas/back', builder: (_, _) => const ComingBackPage()),
        GoRoute(
          path: '/canvas/back/:recall',
          builder: (_, state) => BackPage(state.pathParameters['recall']!),
        ),
        GoRoute(
          path: '/canvas/then/:page',
          builder: (_, state) => ThenAndNowPage(state.pathParameters['page']!),
        ),
      ],
    );
    app = ProviderContainer(
      overrides: [
        hobbyProvider.overrideWithValue(journalApp),
        preferencesProvider.overrideWithValue(preferences),
        hasEverythingProvider.overrideWithValue(false),
        hasDigitalProvider.overrideWithValue(true),
        planBellProvider.overrideWithValue(bell),
        collectionApiProvider.overrideWithValue(api),
        photoUploaderProvider.overrideWithValue(_Uploader()),
        photoPickerProvider.overrideWithValue((_) async => XFile.fromData(photo)),
      ],
    );
    addTearDown(app.dispose);
    app.listen(comingBackProvider, (_, _) {});
    void look() => app.read(comingBackProvider.notifier).look(shelf);
    shelf.onWritten = look;
    look();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: theme ?? AppTheme.light(),
          locale: Locale(appLanguage == AppLanguage.indonesian ? 'id' : 'en'),
          supportedLocales: const [Locale('en'), Locale('id')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: PictureScope(find: (_) => MemoryImage(photo), child: child!),
          ),
          routerConfig: router,
        ),
      ),
    );
  }

  Future<void> leave(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 3);
  }

  Recall came({int number = 1, bool yearly = false}) => Recall(
    id: 'r$number',
    page: OnPaper.page(idOf(number)),
    day: yesterday,
    yearly: yearly,
    words: 'Masih suka kopi yang sama?',
    since: lastYear,
  );

  Future<void> comes(Recall one, {String name = 'Hujan di Café Laut'}) {
    shelf.callPaper(OnPaper.item(one.page)!, name: name, day: lastYear);
    return shelf.recall(one);
  }

  testWidgets('from its own page: set, seen in the list, changed and called off', (tester) async {
    made[idOf(1)] = journal(1);
    await begin(tester, '/seen/${idOf(1)}');
    await until(tester, find.byTooltip('Take me back here'));
    await save(tester, 'p1');
    await tap(tester, find.byTooltip('Take me back here'));
    await until(tester, find.text('In a month'));
    await save(tester, 'p2');
    await tap(tester, find.text('In a month'));
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recalls.length, 1);
    final one = shelf.recalls.values.single;
    expect((one.page, one.day), (OnPaper.page(idOf(1)), monthsAfter(today, 1)));
    expect((shelf.nameOf(one.page), shelf.dayOf(one.page)), ('Hujan di Café Laut', lastYear));
    await becomes(tester, () => bell.asked, 1);
    expect(find.textContaining('See you here again on'), findsOneWidget);
    // What it says now, in the bar too.
    expect(find.byTooltip(RecallSign.spoken(one.day, waits: false)), findsOneWidget);

    // In full, where all about it is.
    await tap(tester, find.text('About'));
    await until(tester, find.text('Take me back here'));
    await save(tester, 'p3');

    router.go('/me');
    await until(tester, find.byType(RecallSign));
    expect(find.text(shortDay(one.day)), findsOneWidget);
    expect(find.text('Coming back'), findsOneWidget);
    await save(tester, 'p4');

    router.go('/edit/${idOf(1)}');
    await until(tester, find.byType(EditItemPage));
    await tap(tester, find.byIcon(Icons.history_rounded));
    await until(tester, find.text('One more day'));
    await tap(tester, find.byIcon(Icons.edit_outlined));
    await tap(tester, find.text('Cancel this reminder'));
    await becomes(tester, () => shelf.recalls.length, 0);
    expect(shelf.labels, isEmpty);
    await until(tester, find.text('This page doesn’t come back.'));
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.recalls.length, 1);
    expect(shelf.nameOf(one.page), 'Hujan di Café Laut');
    await leave(tester);
  });

  testWidgets('back on its day, answered with a new one, and both beside each other', (
    tester,
  ) async {
    made[idOf(1)] = journal(1, photos: 2);
    await begin(tester, '/me', before: () => comes(came()));
    await until(tester, find.textContaining('Masih suka kopi'));
    await save(tester, 'p5');
    await tap(tester, find.textContaining('Masih suka kopi'));
    await until(tester, find.text('Write an answer'));
    expect(find.text('A year ago'), findsWidgets);
    expect(find.text('Hujan di Café Laut'), findsOneWidget);
    await save(tester, 'p6');

    await tap(tester, find.text('Write an answer'));
    await until(tester, find.text('Your answer to'));
    await save(tester, 'p7');
    await tester.enterText(find.byType(EditableText).first, 'Kopi yang sama');
    await settle(tester);
    for (var i = 0; i < 6 && find.byType(NewPhotos).evaluate().isEmpty; i++) {
      await tap(tester, find.text('Next'));
    }
    await tester.ensureVisible(find.text('Add photo'));
    await tap(tester, find.text('Add photo'));
    await settle(tester, 10);
    for (var i = 0; i < 6 && find.text('Add').evaluate().isEmpty; i++) {
      await tap(tester, find.text('Next'));
    }
    await tap(tester, find.text('Add'));
    await until(tester, find.text('Then and now'));
    await settle(tester, 12);
    final (then, answer) = (OnPaper.page(idOf(1)), OnPaper.page(idOf(77)));
    expect(shelf.chainOf(then), [then, answer]);
    expect(shelf.nameOf(answer), 'Kopi yang sama');
    expect(shelf.recalls['r1']!.seen, yesterday);
    expect(find.text('Then'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    await save(tester, 'p8');

    // Large, and shared as one picture.
    await tap(tester, find.bySemanticsLabel('Kopi yang sama'));
    await until(tester, find.byTooltip('Open the journal'));
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.text('Share'));
    await until(tester, find.byType(SharePage));
    await settle(tester, 10);
    await save(tester, 'p9');
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.text('Open the journal'));
    await until(tester, find.text('journal ${idOf(77)}'));
    router.pop();
    await until(tester, find.text('Then and now'));

    // And so on, year after year.
    await tap(tester, find.text('Go on next year'));
    await until(tester, find.text('In a month'));
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recalls.length, 2);
    router.pop();
    // What brought it back is done with.
    await until(tester, find.text('Remind me again'));
    expect(find.text('Write an answer'), findsNothing);
    await leave(tester);
  });

  testWidgets('in the list with the pages made here, and one that’s gone', (tester) async {
    for (var i = 1; i <= 300; i++) {
      made[idOf(i)] = journal(i, name: 'Jurnal $i');
    }
    await begin(
      tester,
      '/canvas/back',
      before: () async {
        for (var i = 2; i <= 300; i++) {
          final page = OnPaper.page(idOf(i));
          shelf.labels[page] = PageLabel(name: 'Jurnal $i', day: lastYear);
          shelf.recalls['r$i'] = Recall(
            id: 'r$i',
            page: page,
            day: today.add(Duration(days: i)),
            words: i == 250 ? 'Cari aku' : '',
          );
        }
        await comes(came(number: 999), name: 'Sudah tiada');
      },
    );
    await until(tester, find.text('All 300'));
    expect(find.text('Waiting for you'), findsOneWidget);
    expect(find.textContaining('Paper journal'), findsWidgets);
    await save(tester, 'p10');
    await tester.enterText(find.byType(TextField), 'cari aku');
    await until(tester, find.text('Jurnal 250'));
    expect(find.text('Jurnal 2'), findsNothing);
    await tap(tester, find.byTooltip('Change'));
    await until(tester, find.text('Open the journal'));
    await tap(tester, find.text('Open the journal'));
    await until(tester, find.text('journal ${idOf(250)}'));
    router.go('/canvas/back/r999');
    await until(tester, find.text('This page isn’t in a journal here any more.'));
    await leave(tester);
  });

  testWidgets('the phone shows its photo beside the words, unless it’s a sensitive one', (
    tester,
  ) async {
    made[idOf(1)] = journal(1);
    made[idOf(2)] = journal(2, sensitive: true);
    await begin(
      tester,
      '/',
      before: () async {
        for (final number in [1, 2]) {
          await comes(came(number: number).but(day: monthsAfter(today, number)));
        }
      },
    );
    final (first, second) = (
      shelf.recallFile(OnPaper.page(idOf(1))),
      shelf.recallFile(OnPaper.page(idOf(2))),
    );
    await withPictures(() async {
      await tester.runAsync(() => app.read(planRingsProvider).look(shelf));
      await becomes(tester, first.existsSync, true);
      await settle(tester, 10);
    });
    expect(second.existsSync(), isFalse);
    expect([for (final ring in bell.rings) ring.picture], [first.path, second.path]);
    await leave(tester);
  });

  for (final (name, size, text, dark) in [
    ('large letters', const Size(360, 800), 1.6, false),
    ('a low phone', const Size(360, 640), 1.0, false),
    ('a tablet in the dark', const Size(1180, 820), 1.0, true),
  ]) {
    testWidgets('everything fits: $name', (tester) async {
      appLanguage = AppLanguage.indonesian;
      final key = name.split(' ').last;
      made[idOf(1)] = journal(1, photos: 3);
      made[idOf(2)] = journal(2, name: 'Kopi yang sama', day: today);
      await begin(
        tester,
        '/me',
        size: size,
        text: text,
        theme: dark ? AppTheme.dark() : null,
        before: () => comes(came(yearly: true)),
      );
      await until(tester, find.byType(RecallSign));
      await save(tester, 'q1$key');
      router.go('/seen/${idOf(1)}');
      await until(tester, find.byIcon(Icons.history_rounded));
      await save(tester, 'q2$key');
      router.go('/canvas/back/r1');
      await until(tester, find.text(tr('Write an answer')));
      await save(tester, 'q3$key');
      await tester.runAsync(
        () => shelf.answerOnPaper(idOf(1), idOf(2), name: 'Kopi yang sama', day: today),
      );
      router.go('/canvas/then/${OnPaper.page(idOf(2))}');
      await until(tester, find.text(tr('Then')));
      await save(tester, 'q4$key');
      router.go('/items/new/creation?answers=${idOf(1)}');
      await until(tester, find.text(tr('Your answer to')));
      await save(tester, 'q5$key');
      await leave(tester);
    });
  }
}
