import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Makes the [SkeletonBox]es inside it breathe while content loads (still when the
/// device asks for less motion). Read out as [label]; the boxes themselves are silent.
class Skeleton extends StatefulWidget {
  const Skeleton({required this.label, required this.child, super.key});

  final String label;
  final Widget child;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
    value: 1,
  );
  late final _opacity = Tween<double>(
    begin: 0.45,
    end: 1,
  ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      unawaited(_pulse.repeat(reverse: true));
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: widget.label,
    excludeSemantics: true,
    child: FadeTransition(opacity: _opacity, child: widget.child),
  );
}

/// A grey stand-in for something still loading: a line of text, a photo, a button.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({this.width, this.height, this.radius = 4, super.key});

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}
