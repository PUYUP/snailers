import 'package:material_ui/material_ui.dart' hide Ink;

import 'page_painter.dart';
import 'rolls.dart';
import 'shelf.dart';
import 'skeletons.dart';
import 'things.dart';

/// Two pages of a journal, to show what can be made.
class PageSample extends StatelessWidget {
  const PageSample({super.key});

  static const _size = BookSize.a6;

  static Tape _strip(String roll, Offset from, Offset to) =>
      Tape(id: roll, roll: roll, width: 13, seed: 5, line: [from, to]);

  static Ink _ink(Nib nib, Color color, List<Offset> points, {double size = 1, String? print}) =>
      Ink.drawn('$nib$points', [
        Stroke(nib: nib, color: color, size: size, points: points, seed: 3, print: print),
      ]);

  @override
  Widget build(BuildContext context) {
    final page = _size.page;
    final rolls = allRolls.map((roll) => roll.id).toList();
    final decorated = Leaf(
      paper: const Paper(),
      things: [
        _ink(Nib.sponge, const Color(0xFFF2937E), const [
          Offset(28, 44),
          Offset(74, 52),
        ], size: 1.8),
        _strip(rolls[2], const Offset(-4, 16), const Offset(70, 12)),
        _ink(
          Nib.stamp,
          const Color(0xFF84492A),
          const [Offset(52, 50)],
          size: 2,
          print: allStickers[1],
        ),
        Frame(
          id: 'heart',
          form: FrameForm.heart,
          pose: const Pose(Offset(76, 98), turn: 0.2),
          size: const Size(26, 24),
          filled: const Color(0xFFD9574A),
          blend: (to: const Color(0xFFFFE5A6), lean: Lean.slant),
        ),
        _strip(rolls[3], const Offset(30, 134), const Offset(110, 128)),
      ],
    );
    final week = Leaf(
      paper: const Paper(),
      things: Skeleton.week.build(page, const Color(0xFF6B5443)),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 14,
      children: [
        for (final (leaf, turn) in [(decorated, -0.04), (week, 0.03)])
          Flexible(
            child: Transform.rotate(
              angle: turn,
              child: FittedBox(
                child: LeafThumb(leaf: leaf, size: _size, pictures: (_) => null, height: 180),
              ),
            ),
          ),
      ],
    );
  }
}
