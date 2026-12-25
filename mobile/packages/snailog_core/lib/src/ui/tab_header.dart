import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// A tab's top bar, on the page's own colour with round white buttons, reaching under the
/// status bar: the title, actions on the right, and [leading] before it. In a
/// [HeaderLayout] it stays put.
/// While searching, [searchField] takes the title's place.
class TabHeader extends StatelessWidget {
  const TabHeader({
    required this.title,
    this.leading,
    this.actions = const [],
    this.searchField,
    super.key,
  });

  /// Its height under the status bar: at rest, and slimmed down in a [HeaderLayout].
  static const fullHeight = 76.0;
  static const slimHeight = 56.0;

  /// Its round buttons shrink along, so the space around them stays in proportion.
  static double _button(double slim) => lerpDouble(44, 36, slim)!;

  final String title;

  /// Before the title, such as the way back to the hobby grid.
  final Widget? leading;
  final List<Widget> actions;
  final Widget? searchField;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bar = theme.appBarTheme.backgroundColor ?? theme.colorScheme.primary;
    final onBar = theme.appBarTheme.foregroundColor ?? theme.colorScheme.onPrimary;
    final top = MediaQuery.paddingOf(context).top;
    final slim = _Slim.of(context);
    return Material(
      color: bar,
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: onBar,
            backgroundColor: theme.colorScheme.surfaceContainerLow,
            minimumSize: Size.zero, // phones hold it at 40 otherwise
            fixedSize: Size.square(_button(slim)),
            iconSize: lerpDouble(24, 20, slim),
            padding: EdgeInsets.zero,
            // Smaller to look at, not to tap.
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(leading == null ? 24 : 18, top, 18, 0),
          child: SizedBox(
            height: lerpDouble(fullHeight, slimHeight, slim),
            // Very large text is held back a little, to stay within the bar.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Row(
                children: [
                  if (leading case final leading?) ...[leading, const SizedBox(width: 12)],
                  Expanded(
                    child:
                        searchField ??
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: onBar,
                              fontSize: lerpDouble(24, 20, slim),
                            ),
                          ),
                        ),
                  ),
                  for (final action in actions) ...[const SizedBox(width: 4), action],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How far the header above is slimmed down: 0 full, 1 slim.
class _Slim extends InheritedWidget {
  const _Slim({required this.amount, required super.child});

  final double amount;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Slim>()?.amount ?? 0;

  @override
  bool updateShouldNotify(_Slim old) => old.amount != amount;
}

/// A [TabHeader] that stays on top while [child] scrolls under it, so the way Home is
/// always at hand. Once scrolling starts it slims down; back at the top it takes
/// its full height again.
///
/// The list keeps its size meanwhile (it would jump, and a short one could never scroll):
/// it starts under the slim header, its first [room] pixels left empty for the full one.
class HeaderLayout extends StatefulWidget {
  const HeaderLayout({required this.header, required this.child, super.key});

  final TabHeader header;
  final Widget child;

  /// Goes first in [child]'s list.
  static const room = SizedBox(height: TabHeader.fullHeight - TabHeader.slimHeight);

  @override
  State<HeaderLayout> createState() => _HeaderLayoutState();
}

class _HeaderLayoutState extends State<HeaderLayout> {
  bool _under = false;

  /// Only the page's own list counts, not the rows of pills or photos inside it.
  bool _moved(ScrollMetrics metrics, int depth) {
    if (depth == 0 && metrics.axis == Axis.vertical) {
      final under = metrics.extentBefore > 0;
      if (under != _under) setState(() => _under = under);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          top: MediaQuery.paddingOf(context).top + TabHeader.slimHeight,
          // Also when another list takes its place, starting at its top.
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (moved) => _moved(moved.metrics, moved.depth),
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (moved) => _moved(moved.metrics, moved.depth),
              child: widget.child,
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: _under ? 1 : 0),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, amount, header) => _Slim(amount: amount, child: header!),
            child: widget.header,
          ),
        ),
      ],
    );
  }
}

/// The search field in a [TabHeader]: a slim pill, as high as the round buttons beside it.
class HeaderSearch extends StatelessWidget {
  const HeaderSearch({required this.hint, required this.onSubmitted, this.controller, super.key});

  final String hint;
  final ValueChanged<String> onSubmitted;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = theme.textTheme.bodyMedium;
    final height = TabHeader._button(_Slim.of(context));
    OutlineInputBorder pill(BorderSide side) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: side);
    return TextField(
      controller: controller,
      autofocus: true,
      textInputAction: TextInputAction.search,
      textAlignVertical: TextAlignVertical.center,
      style: style,
      decoration: InputDecoration(
        isDense: true,
        constraints: BoxConstraints(minHeight: height),
        contentPadding: const EdgeInsets.fromLTRB(0, 6, 16, 6),
        hintText: hint,
        hintStyle: style?.copyWith(color: colors.onSurfaceVariant),
        prefixIcon: Icon(Icons.search, size: 20, color: colors.onSurfaceVariant),
        prefixIconConstraints: BoxConstraints(minWidth: 42, minHeight: height),
        enabledBorder: pill(BorderSide.none),
        focusedBorder: pill(BorderSide(color: colors.primary, width: 1.5)),
      ),
      onSubmitted: onSubmitted,
    );
  }
}
