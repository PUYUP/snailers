import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/home/home_order.dart' show hasDigitalProvider;
import 'package:snailog_core/src/features/news/whats_new.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  tearDown(() => appLanguage = AppLanguage.english);

  late SharedPreferences preferences;
  late ProviderContainer container;
  final shot = GlobalKey();

  Future<void> open(
    WidgetTester tester, {
    required bool already,
    Map<String, Object> remembered = const {},
    bool digital = true,
    Size size = const Size(390, 844),
    double text = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    SharedPreferences.setMockInitialValues(remembered);
    preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        hasDigitalProvider.overrideWithValue(digital),
      ],
    );
    addTearDown(container.dispose);
    // As the app does it once it knows who's signed in.
    container.read(newsProvider.notifier).signedIn(already: already);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp.router(
            key: UniqueKey(),
            theme: AppTheme.light(),
            routerConfig: GoRouter(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) => const TellsNews(child: Scaffold(body: Text('home'))),
                ),
                GoRoute(path: Routes.canvas, builder: (_, _) => const Text('books')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('who had the app before the update is told once', (tester) async {
    await open(tester, already: true);
    expect(find.byType(WhatsNewSheet), findsOneWidget);
    expect(preferences.getInt(News.key), News.latest);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(WhatsNewSheet), findsNothing);
    expect(find.text('home'), findsOneWidget);

    await open(tester, already: true, remembered: {News.key: News.latest});
    expect(find.byType(WhatsNewSheet), findsNothing);
  });

  testWidgets('from there to the digital journal', (tester) async {
    await open(tester, already: true);
    await tester.tap(find.text('Open the digital journal'));
    await tester.pumpAndSettle();
    expect(find.text('books'), findsOneWidget);
  });

  testWidgets('someone new has had the story, and is never told', (tester) async {
    await open(tester, already: false);
    expect(find.byType(WhatsNewSheet), findsNothing);
    expect(preferences.getInt(News.key), News.latest);
    await open(tester, already: true, digital: false);
    expect(find.byType(WhatsNewSheet), findsNothing, reason: 'nothing to tell');
    expect(preferences.getInt(News.key), isNull);
  });

  testWidgets('it fits in every language, on a small phone with large letters', (tester) async {
    await tester.runAsync(() async {
      for (final font in ['PlusJakartaSans', 'Caveat']) {
        final bytes = File('assets/fonts/$font.ttf').readAsBytesSync();
        await (FontLoader(
          'packages/snailog_core/$font',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    });
    for (final language in AppLanguage.values) {
      appLanguage = language;
      for (final (size, text) in const [(Size(390, 844), 1.0), (Size(320, 568), 1.4)]) {
        await open(tester, already: true, size: size, text: text);
        expect(tester.takeException(), isNull, reason: '${language.code} $size');
        expect(find.byType(FilledButton).hitTestable(), findsOneWidget, reason: language.code);
        if (_shots.isEmpty || text > 1) continue;
        await tester.runAsync(() async {
          final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final png = await (await box.toImage(pixelRatio: 2))
              .toByteData(format: ImageByteFormat.png);
          File('$_shots/news-${language.code}.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    }
  });
}
