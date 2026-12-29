import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/responsive.dart';
import 'kept_collection.dart';
import 'what_waits.dart';

/// Wherever something can be done without a connection: that there's none, and how much waits
/// for one ([whatWaitsProvider]). Most of the time there's nothing to say, and nothing there.
class KeptBar extends ConsumerWidget {
  const KeptBar({this.margin = const EdgeInsets.fromLTRB(24, 6, 24, 10), super.key});

  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:offline, :waiting, :refused, :isQuiet) = ref.watch(whatWaitsProvider);
    if (isQuiet) return const SizedBox.shrink();
    final (icon, text, paper) = switch (null) {
      _ when offline => (
        Icons.cloud_off_outlined,
        waiting > 0
            ? tr('No connection · {waiting} kept, sent later', {'waiting': waiting})
            : ref.watch(keptProvider.select((now) => now.whole))
            ? tr('No connection: this is what your phone keeps')
            : tr('No connection right now'),
        AppTheme.butter,
      ),
      _ when refused > 0 => (
        Icons.error_outline_rounded,
        refused == 1
            ? tr('1 change couldn’t be saved')
            : tr('{count} changes couldn’t be saved', {'count': refused}),
        AppTheme.rose,
      ),
      _ => (Icons.cloud_upload_outlined, tr('Sending…'), AppTheme.sage),
    };
    final theme = Theme.of(context);
    return ReadableWidth(
      max: readableRow,
      child: Padding(
        padding: margin,
        child: Semantics(
          liveRegion: true,
          child: Material(
            color: paper.of(context),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push(Routes.kept),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: AppTheme.ink),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        text,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppTheme.ink,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded, size: 22, color: AppTheme.ink),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// On the photo of something that has a change of its own that wasn't sent yet.
class NotSentYet extends ConsumerWidget {
  const NotSentYet({required this.item, super.key});

  final String item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(keptProvider.select((now) => now.waitsFor(item)))) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        shape: BoxShape.circle,
        border: Border.all(color: colors.surface, width: 2),
      ),
      child: Icon(
        Icons.cloud_upload_outlined,
        size: 16,
        color: colors.onSurface,
        semanticLabel: tr('Not sent yet'),
      ),
    );
  }
}
