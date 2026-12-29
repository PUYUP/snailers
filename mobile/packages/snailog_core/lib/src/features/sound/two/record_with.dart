import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../i18n/tr.dart';
import '../sound_recorder.dart';

/// Which phone listens: this one, or another that can lie closer to the paper.
class RecordWith extends ConsumerWidget {
  const RecordWith({super.key});

  static Future<void> open(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    builder: (_) => const RecordWith(),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    void other() {
      final now = ref.read(soundRecorderProvider);
      Navigator.pop(context);
      if (now.about case final about?) {
        unawaited(ref.read(soundRecorderProvider.notifier).useOther(about, title: now.title));
      }
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Record the sound with'),
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: tr('Close'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            _Choice(
              title: tr('This phone'),
              text: tr('The easiest. A microphone that’s plugged in is used by itself.'),
              chosen: true,
              onTap: () => Navigator.pop(context),
            ),
            _Choice(
              title: tr('A second phone'),
              text: tr('It lies close to the paper, so the pen is heard better.'),
              onTap: other,
            ),
            Card.filled(
              color: theme.colorScheme.surfaceContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  spacing: 14,
                  children: [
                    Icon(Icons.phone_android_rounded, color: theme.colorScheme.primary),
                    Expanded(
                      child: Text(
                        tr(
                          'Open snailog on the second phone, with the same account. It asks by itself.',
                        ),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.title,
    required this.text,
    required this.onTap,
    this.chosen = false,
  });

  final String title, text;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return MergeSemantics(
      child: Semantics(
        selected: chosen,
        button: true,
        child: Material(
          color: chosen ? colors.secondaryContainer : colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: chosen ? colors.onSurface : colors.outlineVariant,
              width: chosen ? 2 : 1.5,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(
                spacing: 14,
                children: [
                  Icon(
                    chosen ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: chosen ? colors.onSurface : colors.outline,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleMedium),
                        Text(
                          text,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
