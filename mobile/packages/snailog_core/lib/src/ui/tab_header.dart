import 'package:material_ui/material_ui.dart';

/// A tab's top bar, in the app bar's colours and reaching under the status bar: the
/// title (with a small note under it), actions on the right, and [leading] before it.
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
    final bar = theme.appBarTheme.backgroundColor ?? theme.colorScheme.primary;
    final onBar = theme.appBarTheme.foregroundColor ?? theme.colorScheme.onPrimary;
    final top = MediaQuery.paddingOf(context).top;
    return Material(
      color: bar,
      child: IconButtonTheme(
        data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: onBar)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(leading == null ? 16 : 4, top + 6, 4, 6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                ?leading,
                Expanded(
                  child:
                      searchField ??
                      Semantics(
                        header: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(color: onBar),
                            ),
                            if (note case final note?)
                              Text(
                                note,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: onBar.withValues(alpha: 0.85),
                                ),
                              ),
                          ],
                        ),
                      ),
                ),
                ...actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
