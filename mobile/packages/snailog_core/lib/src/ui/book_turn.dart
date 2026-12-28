import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Pages one after the other, turned with a finger like those of a book: the upper one lifts
/// around its left edge and the next is there beneath it.
class BookTurn extends StatefulWidget {
  const BookTurn({
    required this.count,
    required this.builder,
    this.first = 0,
    this.enabled = true,
    this.onChanged,
    super.key,
  });

  final int count;
  final int first;
  final Widget Function(BuildContext context, int index) builder;

  /// Not while a page is looked at from close by: a finger moves it about then.
  final bool enabled;
  final ValueChanged<int>? onChanged;

  @override
  State<BookTurn> createState() => BookTurnState();
}

class BookTurnState extends State<BookTurn> with SingleTickerProviderStateMixin {
  late final _at = AnimationController.unbounded(
    vsync: this,
    value: widget.first.clamp(0, widget.count - 1).toDouble(),
  );
  late int _page = _at.value.round();

  @override
  void didUpdateWidget(BookTurn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_page < widget.count) return;
    _page = widget.count - 1;
    _at.value = _page.toDouble();
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  void turn(int by) => _to(_page + by);

  void _to(int page) {
    final to = page.clamp(0, widget.count - 1);
    _at.animateTo(
      to.toDouble(),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
    if (to == _page) return;
    _page = to;
    widget.onChanged?.call(to);
  }

  void _released(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0;
    _to(
      speed < -250
          ? _at.value.floor() + 1
          : speed > 250
          ? _at.value.ceil() - 1
          : _at.value.round(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final turns = widget.enabled && widget.count > 1;
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        onHorizontalDragStart: turns ? (_) => _at.stop() : null,
        onHorizontalDragUpdate: turns
            ? (details) => _at.value = (_at.value - details.primaryDelta! / box.maxWidth).clamp(
                0.0,
                widget.count - 1.0,
              )
            : null,
        onHorizontalDragEnd: turns ? _released : null,
        onHorizontalDragCancel: turns ? () => _to(_at.value.round()) : null,
        child: AnimatedBuilder(
          animation: _at,
          builder: (context, _) {
            final upper = _at.value.floor().clamp(0, widget.count - 1);
            final lifted = (_at.value - upper).clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                if (upper + 1 < widget.count)
                  // There already, so that its picture is when it's turned to.
                  Visibility(
                    key: ValueKey(upper + 1),
                    visible: lifted > 0,
                    maintainState: true,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        widget.builder(context, upper + 1),
                        IgnorePointer(
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.22 * (1 - lifted)),
                          ),
                        ),
                      ],
                    ),
                  ),
                Transform(
                  key: ValueKey(upper),
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0006)
                    ..rotateY(lifted * math.pi / 2),
                  child: widget.builder(context, upper),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
