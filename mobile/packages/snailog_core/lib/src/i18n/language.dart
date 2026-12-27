import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/storage/preferences.dart';
import 'tr.dart';

/// The app's language: what they chose on this device (the welcome asks); until then the phone's
/// if we speak it, or else English.
class LanguageController extends Notifier<AppLanguage> {
  static const _key = 'language';

  static AppLanguage? _of(String? code) =>
      AppLanguage.values.where((language) => language.code == code).firstOrNull;

  @override
  AppLanguage build() => appLanguage =
      _of(ref.watch(preferencesProvider)?.getString(_key)) ??
      _of(WidgetsBinding.instance.platformDispatcher.locale.languageCode) ??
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

/// "English · Indonesia", each in its own language: found by who can't read the other one.
class LanguageChoice extends ConsumerWidget {
  const LanguageChoice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final chosen = ref.watch(languageProvider);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final language in AppLanguage.values)
            Semantics(
              selected: language == chosen,
              child: TextButton(
                onPressed: () => ref.read(languageProvider.notifier).choose(language),
                style: TextButton.styleFrom(
                  foregroundColor: language == chosen ? colors.onSurface : colors.onSurfaceVariant,
                  backgroundColor: language == chosen ? colors.primaryContainer : null,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: Text(
                  language.ownName,
                  style: TextStyle(
                    fontWeight: language == chosen ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
