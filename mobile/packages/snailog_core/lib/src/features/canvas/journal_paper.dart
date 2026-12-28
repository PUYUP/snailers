import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import 'canvas_page.dart' show OwnKind;
import 'shelf.dart';

/// The last pages of the journal that's in use, the newest first, in small.
final journalPeekProvider = FutureProvider.autoDispose<List<File>>((ref) async {
  final shelf = await Shelf.open();
  if (!ref.mounted) return const [];
  void again() => ref.invalidateSelf();
  shelf.arrived.addListener(again);
  ref.onDispose(() => shelf.arrived.removeListener(again));
  final book = shelf.current;
  final thumbs = <File>[];
  for (final page in book.pages.reversed.take(6)) {
    if (thumbs.length == 3) break;
    if ((await shelf.read(page)).isEmpty) continue;
    if (await shelf.thumbs.of(page, book.size) case final thumb?) thumbs.add(thumb);
  }
  return thumbs;
});

/// The journals on the home page: a look at the last pages, and the way to the camera for
/// something nice that was just found.
class JournalPaper extends ConsumerWidget {
  const JournalPaper({required this.onOpen, super.key});

  final Future<void> Function(String route) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context).textTheme;
    final pages = ref.watch(journalPeekProvider).value ?? const <File>[];
    final small = theme.bodySmall?.copyWith(color: AppTheme.ink.withValues(alpha: 0.72));
    Future<void> open(String route) async {
      await onOpen(route);
      if (context.mounted) ref.invalidate(journalPeekProvider);
    }

    Widget quick(IconData icon, String label, String spoken, String route) => Expanded(
      child: Semantics(
        button: true,
        label: spoken,
        excludeSemantics: true,
        onTap: () => open(route),
        child: Material(
          color: Colors.white.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => open(route),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Column(
                children: [
                  Icon(icon, size: 24, color: AppTheme.ink),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: theme.bodySmall?.copyWith(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: Column(
        children: [
          // Read out as the paper's own label.
          ExcludeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.auto_stories_outlined, size: 26, color: AppTheme.ink),
                      const SizedBox(height: 10),
                      Text(
                        tr('Digital journal'),
                        style: theme.titleMedium?.copyWith(
                          fontSize: 22,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(tr('Decorate a page by hand'), style: small),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 152,
                  height: 118,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // The newest on top, at the left.
                      for (var index = 2; index >= 0; index--)
                        Positioned(
                          left: index * 36,
                          top: const [4.0, 0.0, 8.0][index],
                          child: Transform.rotate(
                            angle: const [-0.08, 0.05, 0.12][index],
                            child: _Sheet(pages.elementAtOrNull(index)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            spacing: 8,
            children: [
              for (final kind in const [OwnKind.stickers, OwnKind.stamps, OwnKind.papers])
                quick(
                  kind.icon,
                  kind.one,
                  '${kind.one}, ${tr('Make from a photo')}',
                  Routes.canvasThings(kind, true),
                ),
              quick(
                Icons.grid_view_rounded,
                tr('Collection'),
                tr('My collection'),
                Routes.canvasThings(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet(this.page);

  final File? page;

  @override
  Widget build(BuildContext context) => Container(
    width: 78,
    height: 108,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xFFFFFDF7),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: const Color(0x1F3C230F)),
      boxShadow: const [BoxShadow(color: Color(0x404A3420), blurRadius: 6, offset: Offset(0, 3))],
    ),
    child: switch (page) {
      final page? => Image.file(
        page,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox(),
      ),
      null => const SizedBox(),
    },
  );
}
