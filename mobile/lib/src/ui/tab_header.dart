import 'package:material_ui/material_ui.dart';

/// The handwritten title of a tab, with a small note beside it and actions on the right.
/// While searching, [searchField] takes the title's place.
class TabHeader extends StatelessWidget {
  const TabHeader({
    required this.title,
    this.leading,
    this.note,
    this.actions = const [],
    this.searchField,
    super.key,
  });

  final String title;

  /// Before the title, such as the way back to the hobby grid.
  final Widget? leading;
  final String? note;
  final List<Widget> actions;
  final Widget? searchField;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(leading == null ? 22 : 8, 14, 10, 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Row(
          children: [
            ?leading,
            Expanded(
              child:
                  searchField ??
                  Row(
                    children: [
                      Flexible(
                        child: Semantics(
                          header: true,
                          // Long names and narrow phones: smaller, never cut off.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(title, maxLines: 1, style: theme.textTheme.displaySmall),
                          ),
                        ),
                      ),
                      if (note case final note?) ...[
                        const SizedBox(width: 12),
                        Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: Transform.rotate(
                            angle: -0.06,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 112),
                              child: Text(
                                note,
                                maxLines: 2,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontSize: 21,
                                  height: 1,
                                  fontWeight: FontWeight.w500,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}
