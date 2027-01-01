import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart' show journalTable;
import 'package:snailog_core/src/features/canvas/plan_page.dart' show planColourFor, planColours;
import 'package:snailog_core/src/features/profile/presentation/appearance.dart';
import 'package:snailog_core/src/features/profile/presentation/colors_page.dart';
import 'package:snailog_core/src/features/profile/presentation/mix_colors_page.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/theme/oklch.dart';
import 'package:snailog_core/src/theme/palette.dart';
import 'package:snailog_core/src/theme/palette_choice.dart';

double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  test('a colour comes back from OKLCH as it went in', () {
    for (final color in [AppTheme.orange, AppTheme.lilac, AppTheme.sage, AppTheme.ink]) {
      final (:lightness, :strength, :hue) = oklchOf(color);
      final back = oklch(lightness, strength, hue);
      for (final (a, b) in [(color.r, back.r), (color.g, back.g), (color.b, back.b)]) {
        expect(a, closeTo(b, 0.006));
      }
    }
  });

  test('words can be read in every palette and any mix, by day and in the dark', () {
    final palettes = [
      ...AppPalette.all,
      for (var hue = 0; hue < 360; hue += 10)
        for (final harmony in Harmony.values)
          for (final strength in [ColorMix.weakest, 0.9, ColorMix.strongest])
            AppPalette.mixed(ColorMix(hue: hue.toDouble(), harmony: harmony, strength: strength)),
    ];
    for (final palette in palettes) {
      void readable(Color words, Color on, String what, [double least = 4.5]) => expect(
        contrast(words, on),
        greaterThanOrEqualTo(least),
        reason: '$what in ${palette.id} ${palette.mix}',
      );
      for (final theme in [AppTheme.light(palette), AppTheme.dark(palette)]) {
        final colors = theme.colorScheme;
        for (final page in [colors.surface, colors.surfaceContainerLow]) {
          readable(colors.onSurface, page, 'text', 7);
          readable(colors.onSurfaceVariant, page, 'quiet text');
          readable(colors.primary, page, 'links');
        }
        readable(colors.onPrimary, colors.primary, 'on the accent');
        readable(colors.onTertiary, colors.tertiary, 'buttons');
      }
      for (final paper in [
        AppTheme.butter,
        AppTheme.rose,
        AppTheme.sage,
        AppTheme.lilac,
        AppTheme.peach,
        AppTheme.sand,
      ]) {
        readable(AppTheme.ink, palette.dye(paper), 'on paper', 7);
      }
    }
  });

  testWidgets('journals and planners lie on a table in the chosen colours', (tester) async {
    final mixed = AppPalette.mixed(const ColorMix(hue: 300));
    final tables = <Color>{};
    for (final palette in [...AppPalette.all, mixed]) {
      for (final theme in [AppTheme.light(palette), AppTheme.dark(palette)]) {
        late Color table;
        await tester.pumpWidget(
          Theme(
            data: theme,
            child: Builder(
              builder: (context) {
                table = journalTable(context);
                return const SizedBox();
              },
            ),
          ),
        );
        expect(tables.add(table), isTrue, reason: '${palette.id} has a table of its own');
        expect(contrast(theme.colorScheme.onSurface, table), greaterThan(7), reason: palette.id);
        if (palette.isHoney) continue;
        final off = (oklchOf(table).hue - oklchOf(palette.button).hue).abs() % 360;
        expect(math.min(off, 360 - off), lessThan(12), reason: palette.id);
      }
    }
  });

  test('a new planner begins in the chosen colours', () {
    for (final palette in AppPalette.all) {
      final (:main, :soft) = planColourFor(palette);
      expect(planColours.map((one) => (one.main, one.soft)), contains((main, soft)));
      if (palette.isHoney) continue;
      final off = (oklchOf(main).hue - oklchOf(palette.accent).hue).abs() % 360;
      expect(math.min(off, 360 - off), lessThan(15), reason: palette.id);
      expect(contrast(AppTheme.ink, soft), greaterThan(7));
    }
    final mixed = AppPalette.mixed(const ColorMix(hue: 200));
    expect(planColourFor(mixed), (main: mixed.accent, soft: mixed.first));
  });

  test('a mix is kept as it was; nonsense is not', () {
    const mix = ColorMix(hue: 210, harmony: Harmony.square, strength: 0.55);
    expect(ColorMix.parse('$mix'), mix);
    for (final kept in [null, '', '1,2', 'x,square,1', '10,circle,1', 'NaN,square,1']) {
      expect(ColorMix.parse(kept), isNull);
    }
    expect(ColorMix.parse('10,square,99')!.strength, ColorMix.strongest);
  });

  group('choosing', () {
    late SharedPreferences preferences;

    Future<void> pump(WidgetTester tester, {Size size = const Size(390, 844)}) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      preferences = await SharedPreferences.getInstance();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(body: ListView(children: const [Appearance()])),
          ),
          GoRoute(path: Routes.colors, builder: (_, _) => const ColorsPage()),
          GoRoute(path: Routes.mixColors, builder: (_, _) => const MixColorsPage()),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [preferencesProvider.overrideWithValue(preferences)],
          child: Consumer(
            builder: (context, ref, _) => MaterialApp.router(
              theme: AppTheme.light(ref.watch(paletteProvider)),
              routerConfig: router,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('colors')));
      await tester.pumpAndSettle();
    }

    Color app(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(PaletteStudio))).colorScheme.tertiary;
    Color shown(WidgetTester tester) =>
        Theme.of(tester.element(find.byKey(const Key('use-palette')))).colorScheme.tertiary;

    testWidgets('a palette is only looked at until it is used, then remembered', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester);
      final honey = app(tester);
      expect(find.text('In use'), findsOneWidget);

      await tester.tap(find.byKey(const Key('palette-ocean')));
      await tester.pumpAndSettle();
      expect(shown(tester), isNot(honey));
      expect(app(tester), honey);

      await tester.tap(find.text('Use Ocean'));
      await tester.pumpAndSettle();
      expect(app(tester), shown(tester));
      expect(find.text('In use'), findsOneWidget);

      await pump(tester); // opened again
      expect(app(tester), isNot(honey));
    });

    testWidgets('the wheel turns, the shape follows, and the mix is used', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester);
      await tester.tap(find.byKey(const Key('palette-mix')));
      await tester.pumpAndSettle();

      final wheel = tester.getRect(find.byKey(const Key('color-wheel')));
      final gesture = await tester.startGesture(wheel.topCenter + const Offset(0, 8));
      await gesture.moveTo(wheel.centerRight - const Offset(8, 0));
      await gesture.up();
      await tester.tap(find.byKey(const Key('harmony-opposites')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use my mix'));
      await tester.pumpAndSettle();

      final mix = ColorMix.parse(preferences.getString('palette_mix'))!;
      expect(mix.hue, closeTo(90, 3));
      expect(mix.harmony, Harmony.opposites);
      expect(find.text('Colors'), findsWidgets); // back among the rolls, wearing the mix
      expect(find.text('In use'), findsOneWidget);
      expect(oklchOf(app(tester)).hue, closeTo(90, 5));
    });

    for (final size in const [Size(320, 520), Size(844, 390), Size(1200, 800)]) {
      testWidgets('fits $size', (tester) async {
        SharedPreferences.setMockInitialValues({'palette': 'mix'});
        await pump(tester, size: size);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byKey(const Key('palette-mix')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('palette-mix')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('color-wheel'), skipOffstage: false), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
