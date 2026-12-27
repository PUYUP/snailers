import 'id.dart';

/// The languages of the app. Its texts are written in English where they're used; the other
/// languages have a list of what each text is in theirs (`id.dart`).
enum AppLanguage {
  english('en', 'English', 'Hello!'),
  indonesian('id', 'Indonesia', 'Halo!');

  const AppLanguage(this.code, this.ownName, this.hello);

  final String code;

  /// As it calls itself: who looks for it can't read the other one.
  final String ownName;
  final String hello;
}

/// Set by `languageProvider`.
AppLanguage appLanguage = AppLanguage.english;

/// [text] in the app's language, with [values] in the places of the same name:
/// `tr('{count} left', {'count': 3})`. A text that isn't in the list stays English.
String tr(String text, [Map<String, Object?> values = const {}]) {
  final said = appLanguage == AppLanguage.indonesian ? indonesian[text] ?? text : text;
  if (values.isEmpty) return said;
  return said.replaceAllMapped(
    _place,
    (place) => values.containsKey(place[1]) ? '${values[place[1]]}' : place[0]!,
  );
}

final _place = RegExp(r'\{(\w+)\}');

/// "1 creation", "3 creations".
String counted(int count, String one, String more) => '$count ${tr(count == 1 ? one : more)}';
