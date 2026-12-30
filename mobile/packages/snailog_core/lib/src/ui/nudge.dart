import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Moves something now and then, so it's noticed, and leaves it alone in between. Not at all for
/// who wants no movement.
class Nudge extends StatefulWidget {
  const Nudge({
    required this.every,
    required this.lasts,
    required this.builder,
    this.on = true,
    this.child,
    super.key,
  });

  final Duration every;
  final Duration lasts;
  final bool on;

  /// From 0 to 1 each time; 0 in between.
  final ValueWidgetBuilder<double> builder;
  final Widget? child;

  @override
  State<Nudge> createState() => _NudgeState();
}

class _NudgeState extends State<Nudge> with SingleTickerProviderStateMixin {
  late final AnimationController _moves;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    _moves = AnimationController(vsync: this, duration: widget.lasts);
  }

  void _move() => unawaited(
    _moves.forward(from: 0).then((_) {
      if (mounted) _moves.value = 0;
    }),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(Nudge old) {
    super.didUpdateWidget(old);
    _follow();
  }

  void _follow() {
    if (!widget.on || MediaQuery.disableAnimationsOf(context)) {
      _again?.cancel();
      _again = null;
    } else if (_again == null) {
      _move();
      _again = Timer.periodic(widget.every, (_) => _move());
    }
  }

  @override
  void dispose() {
    _again?.cancel();
    _moves.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder(valueListenable: _moves, builder: widget.builder, child: widget.child);
}
