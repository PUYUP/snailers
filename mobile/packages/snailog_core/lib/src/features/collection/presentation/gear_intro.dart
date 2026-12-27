import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show KindEnum;

import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/controls.dart' show StockMeter;
import '../../../ui/washi.dart';
import '../../modules/hobbies.dart' show GearExamples;
import 'labels.dart';
import '../../../i18n/tr.dart';

/// Where the materials (or the tools) will be, while there are none: what they are, some
/// examples, how one is used from start to end, and what the other kind is.
class GearIntro extends StatelessWidget {
  const GearIntro({
    required this.kind,
    required this.title,
    required this.otherTitle,
    required this.examples,
    required this.onAdd,
    required this.onOther,
    super.key,
  });

  final KindEnum kind;

  /// What the hobby calls them, and the other kind: "Materials" and "Tools".
  final String title;
  final String otherTitle;
  final GearExamples examples;
  final VoidCallback onAdd;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tools = kind == KindEnum.durable;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    final steps = [
      for (final (index, words) in examples.story.map(tr).indexed)
        (words: words, last: index == examples.story.length - 1),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TapedSheet(
                color: kind.tint.of(context),
                tape: tools ? const Color(0xFFA08BE0) : const Color(0xFF8DB36B),
                pattern: tools ? WashiPattern.dots : WashiPattern.gingham,
                child: Theme(
                  data: AppTheme.onPaper(context),
                  child: Builder(
                    builder: (context) {
                      final theme = Theme.of(context);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tools ? tr('You keep using them') : tr('They run out as you use them'),
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tools
                                ? tr(
                                    '{title} stay with you, page after page. snailog counts how often you reach for each one.',
                                    {'title': title},
                                  )
                                : tr(
                                    '{title} get less with every use. snailog counts down, so you know what’s left.',
                                    {'title': title},
                                  ),
                            style: theme.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final (index, name) in examples.names.map(tr).indexed)
                                Transform.rotate(
                                  angle: index.isEven ? -0.025 : 0.025,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.print,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Text(
                                      name,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 34),
              Text(
                tr('For example, {example}', {'example': tr(examples.example)}),
                style: AppTheme.handwriting.copyWith(fontSize: 25, color: colors.onSurface),
              ),
              const SizedBox(height: 12),
              for (final (index, step) in steps.indexed)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 34,
                        child: Column(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: step.last ? colors.tertiary : colors.surfaceContainerLow,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: step.last ? colors.tertiary : colors.outline,
                                  width: 1.5,
                                ),
                              ),
                              child: Text(
                                '${index + 1}',
                                textScaler: TextScaler.noScaling,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: step.last ? colors.onTertiary : null,
                                ),
                              ),
                            ),
                            if (!step.last)
                              Expanded(child: Container(width: 2, color: colors.outline)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(top: 5, bottom: step.last ? 0 : 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                step.words,
                                style: step.last
                                    ? theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      )
                                    : theme.textTheme.bodyMedium,
                              ),
                              // What the app makes of it: a bar that gets shorter.
                              if (step.last && !tools)
                                const SizedBox(width: 190, child: StockMeter(used: 0.15)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 26),
              FilledButton(
                onPressed: onAdd,
                child: Text(
                  tr('Add {x}', {'x': tools ? tr('something I use') : tr('something I have')}),
                ),
              ),
              const SizedBox(height: 14),
              Text.rich(
                TextSpan(
                  text: tools
                      ? tr('Does it run out, like stickers? ')
                      : tr('Does it last, like a pen? '),
                  children: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: Semantics(
                        button: true,
                        child: InkWell(
                          onTap: onOther,
                          child: Text(
                            tr('See {otherTitle}', {'otherTitle': otherTitle}),
                            style: muted?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
                style: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
