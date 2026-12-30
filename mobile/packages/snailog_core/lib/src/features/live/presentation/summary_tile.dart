import 'package:material_ui/material_ui.dart';

import '../../../i18n/tr.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';

/// How many there are of one kind, to tap for the list of them.
class SummaryTile extends StatelessWidget {
  const SummaryTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.count,
    required this.onTap,
    this.selected,
    super.key,
  });

  static const height = 68.0;

  final IconData icon;
  final Color color;
  final String label;
  final int count;

  /// Null when it can't be tapped.
  final VoidCallback? onTap;

  /// Whether its list is the one that's shown, where one of them always is.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final on = selected ?? false;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: '$count ${small(label)}',
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: count == 0 && !on ? 0.45 : 1,
        child: Material(
          color: color.of(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: on
                ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 2.5)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 22, color: AppTheme.ink),
                          const SizedBox(width: 6),
                          Text(
                            '$count',
                            style: text.titleLarge?.copyWith(
                              color: AppTheme.ink,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        style: text.labelMedium?.copyWith(
                          color: AppTheme.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
