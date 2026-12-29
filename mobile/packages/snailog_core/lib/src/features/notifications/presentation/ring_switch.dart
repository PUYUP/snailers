import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme.dart';

/// Something that may ring the phone, and whether it does.
class RingSwitch extends StatelessWidget {
  const RingSwitch({
    required this.color,
    required this.icon,
    required this.title,
    required this.body,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String body;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      value: value,
      onChanged: onChanged,
      secondary: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: AppTheme.lit(context, color),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, color: AppTheme.ink, size: 24),
      ),
      title: Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      subtitle: Text(
        body,
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
