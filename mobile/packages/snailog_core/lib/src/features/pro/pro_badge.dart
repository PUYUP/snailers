import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';

/// Marks what comes with snailog PRO.
class ProBadge extends StatelessWidget {
  const ProBadge({this.small = false, this.sound = false, super.key});

  final bool small;

  /// With PRO + Recording only.
  final bool sound;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: small ? 7 : 10, vertical: small ? 2 : 3),
    decoration: BoxDecoration(color: AppTheme.ink, borderRadius: BorderRadius.circular(9)),
    child: Text(
      sound ? tr('PRO + Recording') : 'PRO',
      maxLines: 1,
      textScaler: small ? TextScaler.noScaling : null,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: AppTheme.butter,
        fontSize: small ? 11.5 : null,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

/// [child] with the mark on its corner, while it's still to be had.
class ProTagged extends StatelessWidget {
  const ProTagged({required this.tagged, required this.child, super.key});

  final bool tagged;
  final Widget child;

  @override
  Widget build(BuildContext context) => tagged
      ? Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            const Positioned(top: -3, right: -5, child: ProBadge(small: true)),
          ],
        )
      : child;
}
