import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// A small part of what a paper is about, right on it: four of them fit side by side.
class QuickTile extends StatelessWidget {
  const QuickTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.count,
    this.spoken,
    this.iconColor = AppTheme.ink,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String label;

  /// How many there are, beside the icon.
  final int? count;
  final String? spoken;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w700);
    return Semantics(
      button: true,
      label: spoken ?? label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              children: [
                SizedBox(
                  height: 24,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Icon(icon, size: 24, color: iconColor),
                        if (count case final count?) ...[
                          const SizedBox(width: 4),
                          Text(
                            '$count',
                            style: style?.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, textAlign: TextAlign.center, style: style),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What a journal is for, over its quick tiles: something new in it.
class StartButton extends StatelessWidget {
  const StartButton({required this.label, required this.onTap, super.key});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: AppTheme.ink,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: onTap,
      icon: const Icon(Icons.add_rounded, size: 22),
      label: Text(label, textAlign: TextAlign.center),
    ),
  );
}
