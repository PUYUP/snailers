import 'package:material_ui/material_ui.dart';

/// Pills to filter a list, sunny when chosen.
class FilterTabs extends StatelessWidget {
  const FilterTabs({
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.counts,
    super.key,
  });

  final List<String> labels;

  /// How many each tab holds, shown beside its label (null: not known yet).
  final List<int?>? counts;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = theme.textTheme.titleSmall!.copyWith(fontSize: 16);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              for (final (index, label) in labels.indexed) ...[
                if (index > 0) const SizedBox(width: 8),
                Semantics(
                  selected: index == selected,
                  child: TextButton(
                    onPressed: () => onSelected(index),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      minimumSize: const Size(56, 44),
                      shape: const StadiumBorder(),
                      backgroundColor: index == selected
                          ? colors.tertiary
                          : colors.surfaceContainerLow,
                      foregroundColor: index == selected
                          ? colors.onTertiary
                          : colors.onSurfaceVariant,
                      textStyle: index == selected
                          ? style.copyWith(fontWeight: FontWeight.w700)
                          : style,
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
                              color: index == selected
                                  ? colors.onTertiary
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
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
        borderRadius: BorderRadius.circular(5),
        child: LinearProgressIndicator(
          value: 1 - used.clamp(0, 1),
          minHeight: 10,
          backgroundColor: Theme.of(context).colorScheme.outline,
        ),
      ),
    ),
  );
}
