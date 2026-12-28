import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';

/// A frame on the photo, in its dots: [box] as it would lie straight, turned around its middle.
@immutable
class TurnedFrame {
  const TurnedFrame(this.box, [this.turn = 0]);

  final Rect box;
  final double turn;

  Offset get center => box.center;

  Offset _turned(Offset from, double by) => Offset(
    from.dx * math.cos(by) - from.dy * math.sin(by),
    from.dx * math.sin(by) + from.dy * math.cos(by),
  );

  /// A spot of the photo as seen from the frame: there it's straight.
  Offset inward(Offset spot) => center + _turned(spot - center, -turn);

  /// The way [by] on the photo, along the sides of the frame.
  Offset along(Offset by) => _turned(by, -turn);

  /// The way [by] along the sides of the frame, on the photo.
  Offset across(Offset by) => _turned(by, turn);

  bool contains(Offset spot) => box.contains(inward(spot));

  /// What it takes of the photo, with all its corners.
  Rect get bounds {
    final (c, s) = (math.cos(turn).abs(), math.sin(turn).abs());
    return Rect.fromCenter(
      center: center,
      width: box.width * c + box.height * s,
      height: box.width * s + box.height * c,
    );
  }

  /// With other sides, as seen from the frame; the side across stays where it is on the photo.
  TurnedFrame sized(Rect sides) => TurnedFrame(
    Rect.fromCenter(
      center: center + _turned(sides.center - center, turn),
      width: sides.width,
      height: sides.height,
    ),
    turn,
  );

  /// Not outside [room]: smaller when it has to be, and moved.
  TurnedFrame inside(Rect room) {
    final around = bounds;
    final scale = math.min(1.0, math.min(room.width / around.width, room.height / around.height));
    final small = TurnedFrame(
      Rect.fromCenter(center: center, width: box.width * scale, height: box.height * scale),
      turn,
    );
    final it = small.bounds;
    return TurnedFrame(
      small.box.shift(
        Offset(
          math.max(0, room.left - it.left) - math.max(0, it.right - room.right),
          math.max(0, room.top - it.top) - math.max(0, it.bottom - room.bottom),
        ),
      ),
      turn,
    );
  }
}

/// What [frame] has of [photo], lying straight in [to].
void paintTurned(Canvas canvas, ui.Image photo, TurnedFrame frame, Rect to) => canvas
  ..save()
  ..clipRect(to)
  ..translate(to.center.dx, to.center.dy)
  ..scale(to.width / frame.box.width, to.height / frame.box.height)
  ..rotate(-frame.turn)
  ..drawImage(photo, -frame.center, Paint()..filterQuality = FilterQuality.medium)
  ..restore();

const quarterTurn = math.pi / 2;

/// How far [turn] is from the nearest quarter: what the slider is for.
double tiltOf(double turn) => turn - (turn / quarterTurn).round() * quarterTurn;

/// Straight is easy to find: nearly is enough.
double nearlyStraight(double turn) => tiltOf(turn).abs() < 0.02 ? turn - tiltOf(turn) : turn;

/// To turn something a little with a slider, or a quarter with a button.
class TurnRow extends StatelessWidget {
  const TurnRow({
    required this.tilt,
    required this.onStart,
    required this.onTilt,
    required this.onQuarter,
    super.key,
  });

  final double tilt;
  final VoidCallback onStart;
  final ValueChanged<double> onTilt;
  final VoidCallback onQuarter;

  @override
  Widget build(BuildContext context) {
    final degrees = tilt * 180 / math.pi;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 20, 0),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            IconButton(
              tooltip: tr('Turn'),
              onPressed: onQuarter,
              icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
            ),
            Expanded(
              child: Slider(
                // Just short of where the next quarter begins.
                min: -44,
                max: 44,
                value: degrees.clamp(-44, 44),
                semanticFormatterCallback: (value) => '${value.round()}°',
                onChangeStart: (_) => onStart(),
                onChanged: (value) => onTilt(value * math.pi / 180),
              ),
            ),
            SizedBox(
              width: 52,
              child: Text(
                '${degrees.round()}°',
                textAlign: TextAlign.end,
                maxLines: 1,
                softWrap: false,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
