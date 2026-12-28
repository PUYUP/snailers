import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Ink;

import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';
import '../canvas/page_painter.dart' show paintPaper;
import '../canvas/paint.dart';
import '../canvas/rolls.dart';
import '../../ui/washi.dart' show paperShadow;
import '../canvas/shelf.dart';
import '../canvas/things.dart';
import '../canvas/thumbs.dart' show motifPicture;
import 'scenes.dart';

/// A page of a digital journal: a finger pulls washi over it, dabs some ink, puts stickers on
/// and writes. Drawn as the journal itself does it.
class DigitalScene extends StatefulWidget {
  const DigitalScene({super.key});

  @override
  State<DigitalScene> createState() => _DigitalSceneState();
}

class _DigitalSceneState extends State<DigitalScene> {
  final Map<String, ui.Image?> _pictures = {};

  ui.Image? _picture(String id) => _pictures.putIfAbsent(id, () => motifPicture(id));

  @override
  void dispose() {
    for (final picture in _pictures.values) {
      picture?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scene(
    length: const Duration(milliseconds: 4200),
    builder: (context, t) {
      final words = tr('Today was nice.').characters;
      return Center(
        child: Transform.rotate(
          angle: -0.03,
          child: DecoratedBox(
            decoration: const BoxDecoration(boxShadow: paperShadow),
            child: SizedBox(
              width: _PagePainter.page.width * 2,
              height: _PagePainter.page.height * 2,
              child: CustomPaint(
                painter: _PagePainter(t, _picture),
                foregroundPainter: _FingerPainter(t),
                child: Align(
                  alignment: const Alignment(0, 0.52),
                  child: Transform.rotate(
                    angle: -0.04,
                    child: SizedBox(
                      width: 176,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          words
                              .take((words.length * part(t, 0.78, 0.96, Curves.linear)).ceil())
                              .string,
                          style: AppTheme.handwritten(fontSize: 34, color: AppTheme.ink),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

typedef _Move = ({double from, double to, Offset start, Offset end});

const _Move _pull = (from: 0.04, to: 0.2, start: Offset(-6, 17), end: Offset(82, 13));
const _Move _dab = (from: 0.24, to: 0.36, start: Offset(26, 46), end: Offset(80, 54));
const _Move _last = (from: 0.64, to: 0.76, start: Offset(20, 133), end: Offset(112, 128));

/// What's stuck on: which, where, how large, how far turned and when.
const _stuck = [
  ('botanical/1', Offset(29, 50), 34.0, -0.16, 0.4),
  ('cafe/0', Offset(77, 55), 36.0, 0.14, 0.48),
  ('/0', Offset(53, 80), 24.0, 0.1, 0.56),
];

Offset _at(_Move move, double t) =>
    Offset.lerp(move.start, move.end, part(t, move.from, move.to, Curves.easeInOut))!;

class _PagePainter extends CustomPainter {
  const _PagePainter(this.t, this.pictures);

  static const page = Size(105, 142);

  final double t;
  final Pictures pictures;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / page.width)
      ..clipRect(Offset.zero & page);
    paintPaper(canvas, page, const Paper(), pictures);

    if (t > _dab.from) {
      final line = [for (var i = 0; i <= 6; i++) Offset.lerp(_dab.start, _at(_dab, t), i / 6)!];
      paintThing(
        canvas,
        Ink.drawn('ink', [
          Stroke(nib: Nib.sponge, color: const Color(0xFFF2B7A6), size: 2.4, points: line, seed: 3),
        ]),
        pictures,
      );
    }
    _strip(canvas, _pull, 2, 5);
    for (final (id, at, side, turn, start) in _stuck) {
      final down = part(t, start, start + 0.07, Curves.easeOutBack);
      if (t <= start) continue;
      paintThing(
        canvas,
        Sticker(
          id: id,
          picture: id,
          pose: Pose(at, scale: 1.5 - 0.5 * down, turn: turn),
          size: Size.square(side),
        ),
        pictures,
      );
    }
    _strip(canvas, _last, 4, 9);
  }

  void _strip(Canvas canvas, _Move move, int roll, int seed) {
    if (t <= move.from) return;
    final tape = Tape(
      id: 'strip$roll',
      roll: allRolls[roll].id,
      width: 14,
      seed: seed,
      line: [move.start, _at(move, t)],
    );
    t < move.to ? paintPulled(canvas, tape, pictures) : paintTape(canvas, tape, pictures);
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.t != t;
}

/// Where the finger is that does it all.
class _FingerPainter extends CustomPainter {
  const _FingerPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    Offset? at;
    for (final move in [_pull, _dab, _last]) {
      if (t > move.from && t < move.to) at = _at(move, t);
    }
    for (final (_, place, _, _, start) in _stuck) {
      if (t > start - 0.01 && t < start + 0.06) at = place;
    }
    if (at == null) return;
    final spot = at * (size.width / _PagePainter.page.width);
    canvas
      ..drawCircle(spot, 15, Paint()..color = const Color(0x40FFBB2C))
      ..drawCircle(spot, 10, Paint()..color = const Color(0xB3FFBB2C))
      ..drawCircle(
        spot,
        15 + 3 * math.sin(t * 90).abs(),
        Paint()
          ..color = const Color(0x80FFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_FingerPainter old) => old.t != t;
}
