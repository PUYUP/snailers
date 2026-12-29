import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../features/modules/hobbies.dart';
import '../features/modules/presentation/module_scope.dart';

const _snailog = 'snailog';

/// "snailog" as it always looks: letters that hop a little, and a snail's shell for the o,
/// in the colours of the app's hobby. What follows it in [name] ("journal", "PRO") is
/// plain text. Shrinks to the room there is.
class Brand extends StatelessWidget {
  const Brand(this.name, {this.size = 30, this.color, super.key});

  /// Starts with "snailog".
  final String name;
  final double size;

  /// The letters'; the text colour of the theme when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    assert(name.startsWith(_snailog), name);
    final theme = Theme.of(context);
    final mark = _Mark(
      rest: name.substring(_snailog.length).trim(),
      style: theme.textTheme.headlineMedium!.copyWith(
        color: color ?? theme.colorScheme.onSurface,
        fontSize: MediaQuery.textScalerOf(context).scale(size),
        height: 1.25,
        letterSpacing: 0,
      ),
      shell: ModuleScope.maybeOf(context)?.shell ?? amberShell,
    );
    return Semantics(
      label: name,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: CustomPaint(size: mark.size, painter: mark),
      ),
    );
  }
}

class _Mark extends CustomPainter {
  _Mark({required this.rest, required this.style, required this.shell}) {
    var x = 0.0;
    void put(String text, TextStyle style, {double degrees = 0, double drop = 0}) {
      final word = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      _words.add((word: word, x: x, turn: degrees * math.pi / 180, drop: drop * _em));
      x += word.width;
    }

    final bold = style.copyWith(fontWeight: FontWeight.w800);
    const hops = [(-5.0, 0.0), (3.0, -0.03), (-2.0, 0.03), (4.0, 0.0), (-3.0, 0.0)];
    for (final (index, (degrees, drop)) in hops.indexed) {
      put(_snailog[index], bold, degrees: degrees, drop: drop);
      x -= 0.03 * _em;
    }
    x += 0.05 * _em;
    _shellLeft = x;
    x += (_shellSize + 0.02) * _em;
    put('g', bold, degrees: 4);
    if (rest.isNotEmpty) {
      x += 0.26 * _em;
      put(rest, style.copyWith(fontSize: 0.76 * _em, fontWeight: FontWeight.w500));
    }
    final first = _words.first.word;
    _baseline = first.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    size = Size(x, first.height);
  }

  final String rest;
  final TextStyle style;
  final ShellColors shell;

  static const _shellSize = 0.6;

  late final Size size;
  late final double _baseline;
  late final double _shellLeft;
  final _words = <({TextPainter word, double x, double turn, double drop})>[];

  double get _em => style.fontSize!;

  @override
  void paint(Canvas canvas, Size _) {
    for (final (:word, :x, :turn, :drop) in _words) {
      final baseline = word.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      // Around the middle of the letter, on the common baseline.
      final middle = Offset(x + word.width / 2, _baseline - 0.26 * _em + drop);
      canvas
        ..save()
        ..translate(middle.dx, middle.dy)
        ..rotate(turn);
      word.paint(canvas, Offset(-word.width / 2, 0.26 * _em - baseline));
      canvas.restore();
    }
    _paintShell(canvas);
  }

  void _paintShell(Canvas canvas) {
    final side = _shellSize * _em;
    canvas
      ..save()
      ..translate(_shellLeft, _baseline + 0.045 * _em - side);
    paintShell(canvas, side, shell);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Mark old) => old.rest != rest || old.style != style || old.shell != shell;
}

/// The snail's shell alone, [side] wide.
void paintShell(Canvas canvas, double side, ShellColors shell) {
  canvas
    ..save()
    ..scale(side / 100)
    ..drawCircle(const Offset(50, 50), 46, Paint()..color = shell.shell);
  final swirl = Path();
  for (var step = 0; step <= 120; step++) {
    final t = step / 120;
    final angle = t * 4.2 * math.pi - math.pi / 2;
    final reach = 4 + 36.5 * t;
    final point = Offset(50 + reach * math.cos(angle), 50 + reach * math.sin(angle));
    step == 0 ? swirl.moveTo(point.dx, point.dy) : swirl.lineTo(point.dx, point.dy);
  }
  canvas
    ..drawPath(
      swirl,
      Paint()
        ..color = shell.swirl
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    )
    ..restore();
}

/// The shell as a picture: what's recorded is in there. Always amber, in every hobby.
class Shell extends StatelessWidget {
  const Shell({this.size = 24, super.key});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _ShellPainter());
}

class _ShellPainter extends CustomPainter {
  const _ShellPainter();

  @override
  void paint(Canvas canvas, Size size) => paintShell(canvas, size.width, amberShell);

  @override
  bool shouldRepaint(_ShellPainter old) => false;
}
