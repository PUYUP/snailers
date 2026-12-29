import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Larger with two fingers, or with two taps where one wants to look.
class Near extends StatefulWidget {
  const Near({required this.onNear, required this.child, super.key});

  final ValueChanged<bool> onNear;
  final Widget child;

  @override
  State<Near> createState() => _NearState();
}

class _NearState extends State<Near> with SingleTickerProviderStateMixin {
  final _view = TransformationController();
  late final _moving = AnimationController(vsync: this, duration: const Duration(milliseconds: 240))
    ..addListener(_move);
  Animation<Matrix4>? _way;
  Offset _tapped = Offset.zero;
  bool _near = false;

  @override
  void initState() {
    super.initState();
    _view.addListener(_look);
  }

  @override
  void dispose() {
    _moving.dispose();
    _view.dispose();
    super.dispose();
  }

  void _move() => _view.value = _way!.value;

  void _look() {
    final near = _view.value.getMaxScaleOnAxis() > 1.02;
    if (near == _near) return;
    setState(() => _near = near);
    widget.onNear(near);
  }

  void _twice() {
    const scale = 2.6;
    final to = _near
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-_tapped.dx * (scale - 1), -_tapped.dy * (scale - 1), 0, 1)
            ..scaleByDouble(scale, scale, 1, 1));
    _way = Matrix4Tween(
      begin: _view.value,
      end: to,
    ).animate(CurvedAnimation(parent: _moving, curve: Curves.easeOutCubic));
    unawaited(_moving.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (details) => _tapped = details.localPosition,
    onDoubleTap: _twice,
    child: InteractiveViewer(
      transformationController: _view,
      maxScale: 6,
      panEnabled: _near,
      child: Center(child: widget.child),
    ),
  );
}
