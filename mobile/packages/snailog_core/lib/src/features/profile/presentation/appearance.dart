import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../theme/palette_choice.dart';
import '../../../theme/theme_mode.dart';
import '../../../ui/washi.dart';
import '../../collection/presentation/item_detail_page.dart' show SheetBody;
import 'color_preview.dart';
import '../../../ui/packs/pack.dart';
import '../../packs/pack_choice.dart';
import '../../../i18n/language.dart';
import '../../../i18n/tr.dart';

/// Light, dark or as the phone is, each a small page of the app as it would look.
class Appearance extends ConsumerWidget {
  const Appearance({super.key});

  static Map<ThemeMode, String> get _names => {
    ThemeMode.system: tr('Automatic'),
    ThemeMode.light: tr('Light'),
    ThemeMode.dark: tr('Dark'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chosen = ref.watch(themeModeProvider);
    final palette = ref.watch(paletteProvider);
    final pack = ref.watch(packProvider);
    return TapedSheet(
      tape: const Color(0xFFA08BE0),
      pattern: WashiPattern.dots,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Appearance'),
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          Row(
            spacing: 12,
            children: [
              for (final MapEntry(key: mode, value: name) in _names.entries)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: mode == chosen,
                    label: name,
                    excludeSemantics: true,
                    onTap: () => ref.read(themeModeProvider.notifier).choose(mode),
                    child: InkWell(
                      key: Key('theme-${mode.name}'),
                      onTap: () => ref.read(themeModeProvider.notifier).choose(mode),
                      borderRadius: BorderRadius.circular(18),
                      child: Column(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            height: 92,
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: mode == chosen ? colors.tertiary : colors.outline,
                                width: mode == chosen ? 3 : 1.5,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(13),
                              child: Row(
                                children: [
                                  if (mode != ThemeMode.dark)
                                    Expanded(child: _MiniPage(AppTheme.light(palette))),
                                  if (mode != ThemeMode.light)
                                    Expanded(child: _MiniPage(AppTheme.dark(palette))),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              name,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: mode == chosen ? FontWeight.w800 : FontWeight.w600,
                                color: mode == chosen ? colors.onSurface : colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          const DashedRule(),
          const SizedBox(height: 6),
          _Row(
            key: const Key('language'),
            label: tr('Language'),
            onTap: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (sheet) => SheetBody(
                title: tr('Language'),
                children: [LanguageChoice(onChosen: () => Navigator.pop(sheet))],
              ),
            ),
            children: [Text(ref.watch(languageProvider).ownName)],
          ),
          _Row(
            key: const Key('colors'),
            label: tr('Colors'),
            onTap: () => context.push(Routes.colors),
            children: [
              for (final other in AppPalette.all)
                Align(widthFactor: 0.72, child: WashiRoll(other.button, size: 30)),
              const Align(widthFactor: 0.72, child: WashiRoll.wheel(size: 30)),
            ],
          ),
          _Row(
            key: const Key('washi'),
            label: tr('Washi'),
            onTap: () => context.push(Routes.washi),
            children: [
              for (final (index, tape) in pack.tapesOf(context).take(3).indexed)
                Align(
                  widthFactor: 0.8,
                  child: Transform.rotate(
                    angle: index.isEven ? -0.12 : 0.1,
                    child: PackStrip(tape, width: 58),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Opens a page of its own, with some of what's there.
class _Row extends StatelessWidget {
  const _Row({required this.label, required this.children, required this.onTap, super.key});

  final String label;
  final VoidCallback onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            ...children,
            const SizedBox(width: 12),
            const Icon(Icons.arrow_forward_rounded, size: 22),
          ],
        ),
      ),
    ),
  );
}

class _MiniPage extends StatelessWidget {
  const _MiniPage(this.theme);

  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colorScheme;
    Widget bar(double width, Color color) => FractionallySizedBox(
      widthFactor: width,
      child: Container(
        height: 6,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
      ),
    );
    return Container(
      color: colors.surface,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(0.6, colors.onSurface),
          const SizedBox(height: 9),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [bar(0.9, colors.onSurfaceVariant), bar(0.5, colors.tertiary)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
