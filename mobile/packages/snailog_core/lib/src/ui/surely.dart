import 'package:material_ui/material_ui.dart';

import '../i18n/tr.dart';

/// Asks before something is done that changes more than what's in sight, that others see, or
/// that can't be had back: what happens by it, [points] with a sign each, and then the choice.
/// Small things that are undone as easily aren't asked, they're told with the way back.
///
/// [undo] when it can be undone right after; [grave] when something is gone by it.
Future<bool> surely(
  BuildContext context, {
  required String title,
  required String action,
  required List<(IconData, String)> points,
  String? keep,
  bool undo = false,
  bool grave = false,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.paddingOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              for (final (icon, text) in [
                ...points,
                if (undo) (Icons.undo_rounded, tr('You can undo it right after.')),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 14,
                    children: [
                      Icon(icon, size: 24, color: colors.primary),
                      Expanded(
                        child: Text(text, style: const TextStyle(fontSize: 16, height: 1.35)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              FilledButton(
                // Two lines when the letters are large: with room around them.
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  backgroundColor: grave ? colors.error : null,
                  foregroundColor: grave ? colors.onError : null,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(action, textAlign: TextAlign.center),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(keep ?? tr('Cancel')),
              ),
            ],
          ),
        );
      },
    ) ??
    false;

/// For what's gone by it.
(IconData, String) get forGood => (Icons.block_rounded, tr('It can’t be brought back.'));
