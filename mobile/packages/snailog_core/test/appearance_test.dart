import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/collection/presentation/time_taken.dart';
import 'package:snailog_core/src/features/profile/presentation/appearance.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/theme/theme_mode.dart';

void main() {
  Future<SharedPreferences> pump(WidgetTester tester, Widget child) async {
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [preferencesProvider.overrideWithValue(preferences)],
        child: Consumer(
          builder: (context, ref, _) => MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ref.watch(themeModeProvider),
            home: Scaffold(
              body: Padding(padding: const EdgeInsets.all(20), child: child),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return preferences;
  }

  Brightness shown(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(Scaffold))).brightness;

  testWidgets('dark is chosen at once and remembered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pump(tester, const Appearance());
    expect(shown(tester), Brightness.light);
    await tester.tap(find.byKey(const Key('theme-dark')));
    await tester.pumpAndSettle();
    expect(shown(tester), Brightness.dark);

    // Opened again.
    await pump(tester, const Appearance());
    expect(shown(tester), Brightness.dark);
    await tester.tap(find.byKey(const Key('theme-system')));
    await tester.pumpAndSettle();
    expect(shown(tester), Brightness.light); // the phone's
  });

  testWidgets('on paper that stays light, what is written stays dark', (tester) async {
    SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
    await pump(tester, TimeTaken(minutes: 90, onChanged: (_) {}));
    final field = tester.widget<TextField>(find.byKey(const Key('time-m')));
    expect(field.style!.color!.computeLuminance(), lessThan(0.1));
    expect(tester.widget<Text>(find.text('h')).style!.color!.computeLuminance(), lessThan(0.1));
  });
}
