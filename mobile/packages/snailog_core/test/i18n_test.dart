import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/collection/presentation/labels.dart';
import 'package:snailog_core/src/features/live/presentation/live_tab.dart' show duration;
import 'package:snailog_core/src/i18n/dates.dart';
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

  test('every text of the app is there in each language, with the same places in it', () {
    const text = r"'((?:[^'\\]|\\.)*)'";
    final one = RegExp(r'\btr\(\s*' + text);
    final two = RegExp(r'\b(?:counted|many)\(\s*[\w.]+,\s*' + text + r',\s*' + text);
    final lists = [
      for (final language in AppLanguage.values.skip(1)) (language, textsOf(language)),
    ];
    final missing = <String>{};
    for (final file in Directory('lib/src').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.contains('/i18n/')) continue;
      final code = file.readAsStringSync();
      for (final match in [...one.allMatches(code), ...two.allMatches(code)]) {
        for (var group = 1; group <= match.groupCount; group++) {
          final key = match[group]!;
          if (key.startsWith(r'$')) continue; // a word from the server
          for (final (language, texts) in lists) {
            if (!texts.containsKey(_read(key))) {
              missing.add('${language.code}.dart, from ${file.path}: $key');
            }
          }
        }
      }
    }
    expect(missing, isEmpty, reason: 'Add them to these files in lib/src/i18n');

    final place = RegExp(r'\{\w+\}');
    Set<String?> places(String text) => {for (final match in place.allMatches(text)) match[0]};
    for (final (language, texts) in lists) {
      for (final entry in texts.entries) {
        expect(places(entry.value), places(entry.key), reason: '${language.code}: ${entry.key}');
      }
      for (final pack in WashiPack.all) {
        expect(texts, contains(pack.label));
      }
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

  test('months, days and labels are short and small the way each language does it', () {
    for (final language in AppLanguage.values) {
      appLanguage = language;
      expect({for (var month = 1; month <= 12; month++) shortMonth(month)}, hasLength(12));
      expect({for (var day = 0; day < 7; day++) shortWeekday(day)}, hasLength(7));
      expect([for (var month = 1; month <= 12; month++) monthLetter(month)], isNot(contains('')));
    }
    String said(AppLanguage language) {
      appLanguage = language;
      return [
        shortMonth(7),
        monthLetter(7),
        shortWeekday(0),
        monthOfYear(2026, 12),
        tr('New {toLowerCase}', {'toLowerCase': small(tr('Material'))}),
        formatPrice('1234.50', 'EUR'),
      ].join(' | ');
    }

    expect(
      said(AppLanguage.english),
      'Jul | J | Mon | December 2026 | New material | EUR 1,234.50',
    );
    expect(said(AppLanguage.german), startsWith('Jul | J | Mon | Dezember 2026 | '));
    expect(said(AppLanguage.german), allOf(contains('Material |'), endsWith('EUR 1.234,50')));
    expect(said(AppLanguage.french), startsWith('Juil | J | Lun | décembre 2026 | '));
    expect(said(AppLanguage.japanese), startsWith('7月 | 7 | 月 | 2026年12月 | '));
    expect(said(AppLanguage.chinese), startsWith('7月 | 7 | 週一 | 2026年12月 | '));
    expect(said(AppLanguage.thai), startsWith('ก.ค. | 7 | จ. | ธันวาคม 2026 | '));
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
      (const Locale('fr', 'CA'), null, AppLanguage.french),
      (const Locale('pt', 'PT'), null, AppLanguage.portuguese),
      (const Locale('zh', 'TW'), null, AppLanguage.chinese),
      (
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'HK'),
        null,
        AppLanguage.chinese,
      ),
      (const Locale('zh', 'CN'), null, AppLanguage.english),
      (const Locale('nl', 'NL'), null, AppLanguage.english),
      (const Locale('ja', 'JP'), 'zh-Hant', AppLanguage.chinese),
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
