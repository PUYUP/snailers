import 'package:material_ui/material_ui.dart';

/// Tabs to filter a list, underlined when chosen. [trailing] sits at the end of the row.
class FilterTabs extends StatelessWidget {
  const FilterTabs({
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.counts,
    this.trailing,
    super.key,
  });

  final List<String> labels;

  /// How many each tab holds, shown beside its label (null: not known yet).
  final List<int?>? counts;
  final int selected;
  final ValueChanged<int> onSelected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = theme.textTheme.titleSmall!.copyWith(fontSize: 16);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colors.outline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  for (final (index, label) in labels.indexed)
                    Semantics(
                      selected: index == selected,
                      child: TextButton(
                        onPressed: () => onSelected(index),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(64, 48),
                          shape: const RoundedRectangleBorder(),
                          foregroundColor: index == selected
                              ? colors.primary
                              : colors.onSurfaceVariant,
                          textStyle: index == selected
                              ? style.copyWith(fontWeight: FontWeight.w700)
                              : style,
                        ),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: index == selected ? colors.primary : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(label, maxLines: 1, softWrap: false),
                              if (counts?.elementAtOrNull(index) case final count?) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '$count',
                                  style: style.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (trailing case final trailing?) ...[trailing, const SizedBox(width: 8)],
        ],
      ),
    );
  }
}

/// Progress through named steps, on a strip under the top bar: "Step 2 of 4 · Purchase"
/// over one segment per step, the done ones filled in (animated as it moves on).
class StepProgress extends StatelessWidget {
  const StepProgress({required this.steps, required this.current, super.key});

  final List<String> steps;
  final int current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300);
    return Semantics(
      label: 'Step ${current + 1} of ${steps.length}: ${steps[current]}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border(bottom: BorderSide(color: colors.outline)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Step ${current + 1} of ${steps.length}  ·  ',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    TextSpan(
                      text: steps[current],
                      style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var index = 0; index < steps.length; index++) ...[
                    if (index > 0) const SizedBox(width: 6),
                    Expanded(
                      child: AnimatedContainer(
                        duration: duration,
                        curve: Curves.easeOut,
                        height: 5,
                        decoration: BoxDecoration(
                          color: index <= current ? colors.primary : colors.outline,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How much is left: a bar that empties as it gets used up.
class StockMeter extends StatelessWidget {
  const StockMeter({required this.used, super.key});

  /// 0 (untouched) to 1 (all gone).
  final double used;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: 1 - used.clamp(0, 1),
          minHeight: 8,
          backgroundColor: Theme.of(context).colorScheme.outline,
        ),
      ),
    ),
  );
}
