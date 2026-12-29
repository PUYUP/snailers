import 'package:material_ui/material_ui.dart';

import '../core/paged.dart';
import '../i18n/tr.dart';

/// For a list's builder: row [index] is about to be seen, so the next page is asked for when
/// it's one of the last. Not after one that didn't come: that's for [ListEnd].
void nearEnd(Paged<Object?> page, int index, VoidCallback onMore) {
  if (!page.goesOn || index < page.items.length - 8) return;
  // Not during build: it changes the provider's state.
  WidgetsBinding.instance.addPostFrameCallback((_) => onMore());
}

/// Under the last row of a list read page by page: that more is on its way, or the way to
/// ask again when it didn't come.
class ListEnd extends StatelessWidget {
  const ListEnd({
    required this.page,
    required this.onMore,
    this.padding = const EdgeInsets.fromLTRB(24, 12, 24, 32),
    super.key,
  });

  final Paged<Object?> page;
  final VoidCallback onMore;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    if (page.failed) {
      final theme = Theme.of(context);
      return Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('Couldn\'t load this'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            TextButton(onPressed: onMore, child: Text(tr('Try again'))),
          ],
        ),
      );
    }
    // Only while it's really on its way: it moves, also when nobody can see it.
    if (!page.loadingMore) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: const Center(
        child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 1.6)),
      ),
    );
  }
}
