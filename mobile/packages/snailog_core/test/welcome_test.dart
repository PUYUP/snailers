import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/snailog_core.dart' show hobbyProvider;
import 'package:snailog_core/src/app.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/auth/data/auth_repository.dart';
import 'package:snailog_core/src/features/auth/data/google_accounts.dart';
import 'package:snailog_core/src/features/welcome/scenes.dart';
import 'package:snailog_core/src/i18n/tr.dart';

import 'support/hobbies.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _NoGoogle extends Fake implements GoogleAccounts {
  @override
  bool get canSignIn => false;
}

void main() {
  tearDown(() => appLanguage = AppLanguage.english);

  Future<SharedPreferences> open(
    WidgetTester tester, {
    Map<String, Object> remembered = const {},
    Size size = const Size(390, 844),
    double text = 1,
    bool still = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher
      ..textScaleFactorTestValue = text
      ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: still);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    SharedPreferences.setMockInitialValues(remembered);
    final preferences = await SharedPreferences.getInstance();
    final repository = _MockAuthRepository();
    when(repository.hasSession).thenAnswer((_) async => false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repository),
          googleAccountsProvider.overrideWithValue(_NoGoogle()),
          hobbyProvider.overrideWithValue(journalApp),
          preferencesProvider.overrideWithValue(preferences),
        ],
        child: const SnailogApp(),
      ),
    );
    await tester.pump();
    // The page has come in.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    return preferences;
  }

  testWidgets('someone new: the snail, its story, a language, then an account', (tester) async {
    final preferences = await open(tester);
    expect(find.byType(OpeningScene), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(OpeningScene), findsNothing);
    expect(find.text('Once there was a drawer full of stickers.'), findsOneWidget);

    for (final title in ['One evening, a page.', 'Then a whole year of them.']) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Hello!'), findsOneWidget); // English, until they choose
    await tester.ensureVisible(find.text('Indonesia'));
    await tester.tap(find.text('Indonesia'));
    await tester.pumpAndSettle();
    expect(find.text('Halo!'), findsOneWidget);
    expect(preferences.getString('language'), 'id');

    await tester.tap(find.text('Buat akun'));
    await tester.pumpAndSettle();
    expect(find.text('Mulai koleksimu'), findsOneWidget);
    expect(preferences.getBool('welcomed'), isTrue);

    // Back to the languages, not out of the app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Halo!'), findsOneWidget);
  });

  testWidgets('a tap ends the opening, and the story can be skipped', (tester) async {
    await open(tester);
    await tester.tap(find.byType(OpeningScene));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip the story'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your language'), findsOneWidget);
    await tester.tap(find.textContaining('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('on an Indonesian phone the story is told in Indonesian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('id', 'ID');
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.text('Ada laci yang penuh stiker.'), findsOneWidget);
    await tester.tap(find.text('Lewati cerita'));
    await tester.pumpAndSettle();
    expect(find.text('Halo!'), findsOneWidget);
  });

  testWidgets('it comes once', (tester) async {
    await open(tester, remembered: {'welcomed': true});
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
  });

  for (final (size, text, fits) in const [
    (Size(360, 640), 1.0, true),
    (Size(360, 740), 1.15, true),
    (Size(320, 568), 1.3, false),
  ]) {
    testWidgets('on $size with text at $text every language shows, or an arrow leads there', (
      tester,
    ) async {
      // As wide as they are on a phone; the letters of tests are wider.
      await tester.runAsync(() async {
        for (final font in ['PlusJakartaSans', 'Caveat']) {
          final bytes = File('assets/fonts/$font.ttf').readAsBytesSync();
          await (FontLoader(
            'packages/snailog_core/$font',
          )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
        }
      });
      await open(tester, size: size, text: text, still: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip the story'));
      await tester.pumpAndSettle();
      bool shows() {
        final last = tester.getRect(find.text('Polski'));
        return last.bottom < tester.getRect(find.byType(FilledButton)).top;
      }

      final arrow = find.byIcon(Icons.keyboard_arrow_down_rounded);
      expect(shows(), fits);
      expect(arrow, fits ? findsNothing : findsOneWidget);
      if (!fits) {
        await tester.tap(arrow);
        await tester.pumpAndSettle();
        expect(shows(), isTrue);
        expect(arrow, findsNothing);
      }
    });
  }

  for (final (size, text) in const [
    (Size(320, 568), 1.0),
    (Size(360, 640), 2.0),
    (Size(800, 360), 1.3),
    (Size(1024, 1366), 1.0),
  ]) {
    testWidgets('it fits $size with text at $text, without motion', (tester) async {
      await open(tester, size: size, text: text, still: true);
      await tester.pumpAndSettle();
      for (var page = 0; page < 3; page++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Next'), findsNothing);
      for (final language in AppLanguage.values) {
        await tester.ensureVisible(find.text(language.ownName));
        await tester.pumpAndSettle();
        await tester.tap(find.text(language.ownName));
        await tester.pumpAndSettle();
        expect(find.text(language.hello), findsOneWidget);
        expect(tester.takeException(), isNull, reason: language.ownName);
      }
    });
  }
}
