import '../../i18n/tr.dart';

/// The texts of the journal canvas while it's being tried out: Indonesian, or else English.
/// Before everyone gets it they move to `tr` and the lists of all languages.
String say(String indonesian, String english) => switch (appLanguage) {
  AppLanguage.indonesian || AppLanguage.malay => indonesian,
  _ => english,
};
