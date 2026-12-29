import 'dart:ui' show Locale;

import 'de.dart';
import 'es.dart';
import 'fr.dart';
import 'id.dart';
import 'it.dart';
import 'ja.dart';
import 'ko.dart';
import 'ms.dart';
import 'pl.dart';
import 'pt.dart';
import 'th.dart';
import 'zh.dart';

/// The languages of the app. Its texts are written in English where they're used; the other
/// languages have a list of what each text is in theirs (`id.dart`, ...). The server has the
/// same ones (`LANGUAGES` and `locale/`).
enum AppLanguage {
  english('en', 'English', 'Hello!'),
  indonesian('id', 'Indonesia', 'Halo!'),
  malay('ms', 'Melayu', 'Hai!'),
  japanese('ja', '日本語', 'こんにちは！'),
  korean('ko', '한국어', '안녕하세요!'),
  chinese('zh-Hant', '繁體中文', '你好！'),
  thai('th', 'ไทย', 'สวัสดี!'),
  german('de', 'Deutsch', 'Hallo!'),
  french('fr', 'Français', 'Bonjour !'),
  spanish('es', 'Español', '¡Hola!'),
  portuguese('pt-BR', 'Português', 'Olá!'),
  italian('it', 'Italiano', 'Ciao!'),
  polish('pl', 'Polski', 'Cześć!');

  const AppLanguage(this.code, this.ownName, this.hello);

  /// What the server and the phone's memory know it by.
  final String code;

  /// As it calls itself: who looks for it can't read the other ones.
  final String ownName;
  final String hello;

  Locale get locale => switch (this) {
    chinese => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    portuguese => const Locale('pt', 'BR'),
    _ => Locale(code),
  };

  static AppLanguage? withCode(String? code) =>
      values.where((language) => language.code == code).firstOrNull;

  /// The one for a phone set to [locale], if we speak it. Chinese is the traditional kind:
  /// phones in Taiwan and Hong Kong, not those with the simplified one.
  static AppLanguage? forPhone(Locale locale) {
    if (locale.languageCode == 'zh') {
      final traditional = locale.scriptCode == null
          ? const {'TW', 'HK', 'MO'}.contains(locale.countryCode)
          : locale.scriptCode == 'Hant';
      return traditional ? chinese : null;
    }
    return values
        .where((language) => language.locale.languageCode == locale.languageCode)
        .firstOrNull;
  }
}

/// Set by `languageProvider`.
AppLanguage appLanguage = AppLanguage.english;

/// What each English text is in [language]; empty for English itself.
Map<String, String> textsOf(AppLanguage language) => switch (language) {
  AppLanguage.english => const {},
  AppLanguage.indonesian => indonesian,
  AppLanguage.malay => malay,
  AppLanguage.japanese => japanese,
  AppLanguage.korean => korean,
  AppLanguage.chinese => chinese,
  AppLanguage.thai => thai,
  AppLanguage.german => german,
  AppLanguage.french => french,
  AppLanguage.spanish => spanish,
  AppLanguage.portuguese => portuguese,
  AppLanguage.italian => italian,
  AppLanguage.polish => polish,
};

/// [text] in the app's language, with [values] in the places of the same name:
/// `tr('{count} left', {'count': 3})`. A text that isn't in the list stays English.
///
/// Where one English word is several in other languages, what's meant stands behind a bar that
/// is never shown: `tr('Post|verb')`.
String tr(String text, [Map<String, Object?> values = const {}]) {
  final said = textsOf(appLanguage)[text] ?? text.split('|').first;
  if (values.isEmpty) return said;
  return said.replaceAllMapped(
    _place,
    (place) => values.containsKey(place[1]) ? '${values[place[1]]}' : place[0]!,
  );
}

final _place = RegExp(r'\{(\w+)\}');

/// "1 creation", "3 creations".
String counted(int count, String one, String more) => '$count ${tr(count == 1 ? one : more)}';

/// A label inside a sentence: "Material" in "New material". German keeps its capitals.
String small(String label) => appLanguage == AppLanguage.german ? label : label.toLowerCase();
