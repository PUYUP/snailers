import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/theme_mode.dart';
import '../../../ui/washi.dart';

/// Light, dark or as the phone is, each a small page of the app as it would look.
class Appearance extends ConsumerWidget {
  const Appearance({super.key});

  static const _names = {
    ThemeMode.system: 'Automatic',
    ThemeMode.light: 'Light',
    ThemeMode.dark: 'Dark',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chosen = ref.watch(themeModeProvider);
    return TapedSheet(
      tape: const Color(0xFFA08BE0),
      pattern: WashiPattern.dots,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Appearance',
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
                                    Expanded(child: _MiniPage(AppTheme.light())),
                                  if (mode != ThemeMode.light)
                                    Expanded(child: _MiniPage(AppTheme.dark())),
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
        ],
      ),
    );
  }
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
