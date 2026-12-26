import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../theme/palette_choice.dart';
import '../../../ui/washi.dart';
import 'color_preview.dart';

/// The app's colours: tap a roll of tape to see a page in it, then use it everywhere.
class ColorsPage extends ConsumerStatefulWidget {
  const ColorsPage({super.key});

  @override
  ConsumerState<ColorsPage> createState() => _ColorsPageState();
}

class _ColorsPageState extends ConsumerState<ColorsPage> {
  /// Null: the one in use.
  AppPalette? _looking;

  Future<void> _mix() async {
    // Back with a mix in use: that's the one to show.
    if (await context.push<bool>(Routes.mixColors) ?? false) setState(() => _looking = null);
  }

  @override
  Widget build(BuildContext context) {
    final inUse = ref.watch(paletteProvider);
    final looking = _looking ?? inUse;
    return PaletteStudio(
      title: 'Colors',
      palette: looking,
      action: looking == inUse ? 'In use' : 'Use ${looking.label}',
      onAction: looking == inUse
          ? null
          : () {
              ref.read(paletteProvider.notifier).choose(looking);
              setState(() => _looking = null);
            },
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth / 4;
          return Wrap(
            runSpacing: 14,
            children: [
              for (final palette in AppPalette.all)
                SizedBox(
                  width: width,
                  child: _Roll(
                    key: Key('palette-${palette.id}'),
                    label: palette.label,
                    chosen: palette == looking,
                    onTap: () => setState(() => _looking = palette),
                    child: WashiRoll(palette.button),
                  ),
                ),
              SizedBox(
                width: width,
                child: _Roll(
                  key: const Key('palette-mix'),
                  label: 'Mix',
                  chosen: looking.mix != null,
                  onTap: _mix,
                  child: const WashiRoll.wheel(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Roll extends StatelessWidget {
  const _Roll({
    required this.label,
    required this.chosen,
    required this.onTap,
    required this.child,
    super.key,
  });

  final String label;
  final bool chosen;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: chosen,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: chosen ? theme.colorScheme.onSurface : Colors.transparent,
                  width: 3,
                ),
              ),
              child: child,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 14,
                fontWeight: chosen ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A page to choose colours on, all of it in [palette]: the preview above, what to choose
/// with on a sheet of paper below it, beside it on a wide window.
class PaletteStudio extends StatelessWidget {
  const PaletteStudio({
    required this.title,
    required this.palette,
    required this.action,
    required this.onAction,
    required this.child,
    super.key,
  });

  final String title;
  final AppPalette palette;
  final String action;
  final VoidCallback? onAction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Theme(
      data: dark ? AppTheme.dark(palette) : AppTheme.light(palette),
      child: Builder(
        builder: (context) {
          final preview = Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
            child: Center(child: ColorPreview(palette)),
          );
          final tools = Padding(
            padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                child,
                const SizedBox(height: 18),
                FilledButton(
                  key: const Key('use-palette'),
                  onPressed: onAction,
                  child: Text(action),
                ),
              ],
            ),
          );
          final sheet = Theme.of(context).colorScheme.surfaceContainerLow;
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: LayoutBuilder(
              builder: (context, box) {
                if (box.maxWidth >= 720) {
                  return Row(
                    children: [
                      Expanded(child: preview),
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.only(right: 24),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: sheet,
                                  borderRadius: BorderRadius.circular(32),
                                  boxShadow: paperShadow,
                                ),
                                child: tools,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }
                final bottom = DecoratedBox(
                  decoration: BoxDecoration(
                    color: sheet,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Center(
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: tools,
                      ),
                    ),
                  ),
                );
                // The preview takes what's left; where that's too little, the page scrolls.
                if (box.maxHeight >= MediaQuery.textScalerOf(context).scale(580)) {
                  return Column(
                    children: [
                      Expanded(child: preview),
                      bottom,
                    ],
                  );
                }
                return ListView(
                  children: [
                    SizedBox(height: 340, child: preview),
                    bottom,
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}
