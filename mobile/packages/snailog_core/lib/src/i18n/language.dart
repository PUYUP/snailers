import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/storage/preferences.dart';
import 'tr.dart';

/// The app's language: what they chose on this device (the welcome asks); until then the phone's
/// if we speak it, or else English.
class LanguageController extends Notifier<AppLanguage> {
  static const _key = 'language';

  @override
  AppLanguage build() => appLanguage =
      AppLanguage.withCode(ref.watch(preferencesProvider)?.getString(_key)) ??
      AppLanguage.forPhone(WidgetsBinding.instance.platformDispatcher.locale) ??
      AppLanguage.english;

  void choose(AppLanguage language) {
    ref.read(preferencesProvider)?.setString(_key, language.code);
    state = appLanguage = language;
  }
}

final languageProvider = NotifierProvider<LanguageController, AppLanguage>(LanguageController.new);

/// Builds everything under [context] again, pages behind this one too: texts are looked up
/// while building, and what's `const` wouldn't notice the new language.
void rebuildAll(BuildContext context) {
  void visit(Element element) {
    element
      ..markNeedsBuild()
      ..visitChildren(visit);
  }

  (context as Element).visitChildren(visit);
}

/// All languages, each called what it calls itself: found by who can't read the other ones.
/// The phone's own comes first, then English.
class LanguageChoice extends ConsumerWidget {
  const LanguageChoice({this.onChosen, super.key});

  final VoidCallback? onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final chosen = ref.watch(languageProvider);
    final languages = {
      ?AppLanguage.forPhone(WidgetsBinding.instance.platformDispatcher.locale),
      ...AppLanguage.values,
    };
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final language in languages)
          Semantics(
            inMutuallyExclusiveGroup: true,
            checked: language == chosen,
            child: TextButton(
              onPressed: () {
                ref.read(languageProvider.notifier).choose(language);
                onChosen?.call();
              },
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurface,
                backgroundColor: language == chosen
                    ? colors.primaryContainer
                    : colors.surfaceContainerLowest,
                minimumSize: const Size(0, 46),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: const StadiumBorder(),
                side: BorderSide(
                  color: language == chosen ? colors.primary : colors.outline,
                  width: language == chosen ? 2 : 1,
                ),
              ),
              child: Text(
                language.ownName,
                // In the letters of that language, not of the app's.
                locale: language.locale,
                style: TextStyle(
                  fontWeight: language == chosen ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
