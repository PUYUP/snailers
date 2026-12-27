import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/collection/presentation/labels.dart';
import 'package:snailog_core/src/features/live/presentation/live_tab.dart' show duration;
import 'package:snailog_core/src/i18n/id.dart';
import 'package:snailog_core/src/i18n/language.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/ui/packs/pack.dart';

String _read(String literal) => literal
    .replaceAll(r"\'", "'")
    .replaceAll(r'\n', '\n')
    .replaceAll(r'\$', r'$')
    .replaceAll(r'\\', r'\');

void main() {
  tearDown(() => appLanguage = AppLanguage.english);

  test('every text of the app is there in Indonesian, with the same places in it', () {
    const text = r"'((?:[^'\\]|\\.)*)'";
    final one = RegExp(r'\btr\(\s*' + text);
    final two = RegExp(r'\b(?:counted|many)\(\s*[\w.]+,\s*' + text + r',\s*' + text);
    final missing = <String>{};
    for (final file in Directory('lib/src').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.contains('/i18n/')) continue;
      final code = file.readAsStringSync();
      for (final match in [...one.allMatches(code), ...two.allMatches(code)]) {
        for (var group = 1; group <= match.groupCount; group++) {
          final key = match[group]!;
          if (key.startsWith(r'$')) continue; // a word from the server
          if (!indonesian.containsKey(_read(key))) missing.add('${file.path}: $key');
        }
      }
    }
    expect(missing, isEmpty, reason: 'Add them to lib/src/i18n/id.dart');

    final place = RegExp(r'\{\w+\}');
    Set<String?> places(String text) => {for (final match in place.allMatches(text)) match[0]};
    for (final entry in indonesian.entries) {
      expect(places(entry.value), places(entry.key), reason: entry.key);
    }
    for (final pack in WashiPack.all) {
      expect(indonesian, contains(pack.label));
    }
  });

  test('numbers, prices and units are written the Indonesian way', () {
    expect(quantityLabel(3, 'sheet'), '3 sheets');
    expect(formatPrice('15000.00', 'IDR'), 'IDR 15,000');
    appLanguage = AppLanguage.indonesian;
    expect(quantityLabel(3, 'sheet'), '3 lembar');
    expect(quantityLabel(3, 'gulungan'), '3 gulungan');
    expect(quantityLabel(3, ''), 'sisa 3');
    expect(formatPrice('15000.00', 'IDR'), 'Rp15.000');
    expect(formatPrice('1234.50', 'USD'), 'USD 1.234,50');
    expect(duration(const Duration(minutes: 85)), '1 jam 25 mnt');
    expect(counted(2, 'creation', 'creations'), '2 karya');
    expect(tr('not in the list {n}', {'n': 1}), 'not in the list 1');
  });

  Future<ProviderContainer> language(WidgetTester tester, Locale phone, [String? chosen]) async {
    SharedPreferences.setMockInitialValues({'language': ?chosen});
    tester.platformDispatcher.localeTestValue = phone;
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final container = ProviderContainer(
      overrides: [preferencesProvider.overrideWithValue(await SharedPreferences.getInstance())],
    );
    addTearDown(container.dispose);
    return container;
  }

  testWidgets('it starts in the phone’s language or English, until they choose', (tester) async {
    for (final (phone, chosen, expected) in [
      (const Locale('en', 'US'), null, AppLanguage.english),
      (const Locale('id', 'ID'), null, AppLanguage.indonesian),
      (const Locale('fr', 'FR'), null, AppLanguage.english),
      (const Locale('id', 'ID'), 'en', AppLanguage.english),
      (const Locale('en', 'US'), 'id', AppLanguage.indonesian),
    ]) {
      final container = await language(tester, phone, chosen);
      expect(container.read(languageProvider), expected, reason: '$phone, chose $chosen');
    }
  });

  testWidgets('choosing one turns the page over, const parts too, and is remembered', (
    tester,
  ) async {
    final container = await language(tester, const Locale('en', 'US'));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, child) {
            ref.listen(languageProvider, (_, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) => rebuildAll(context));
            });
            return child!;
          },
          child: const MaterialApp(
            home: Scaffold(body: Column(children: [LanguageChoice(), _Word()])),
          ),
        ),
      ),
    );
    expect(find.text('Materials'), findsOneWidget);
    await tester.tap(find.text('Indonesia'));
    await tester.pumpAndSettle();
    expect(find.text('Bahan'), findsOneWidget);
    expect(container.read(preferencesProvider)!.getString('language'), 'id');
  });
}

class _Word extends StatelessWidget {
  const _Word();

  @override
  Widget build(BuildContext context) => Text(tr('Materials'));
}
