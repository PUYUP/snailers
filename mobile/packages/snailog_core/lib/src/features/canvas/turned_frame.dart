import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show HapticFeedback;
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

/// Choosing by finger what's in a frame on a photo of [photo] dots: moved, from nearer, turned.
/// The frame is always on the photo with all its corners.
class Framing {
  Framing(this.photo, {Offset? middle, this.turn = 0, this.most = 6})
    : middle = middle ?? photo.center(Offset.zero);

  final Size photo;

  /// Of the frame, in dots.
  Offset middle;

  /// Of the frame on the photo; to the eye it's the photo that turns, the other way.
  double turn;

  /// How much nearer than the largest frame there can be, and at [most].
  double zoom = 1;
  final double most;

  double _straight = 0;
  ({double zoom, Offset middle, double turn, Offset from}) _began = (
    zoom: 1,
    middle: Offset.zero,
    turn: 0,
    from: Offset.zero,
  );

  /// Of the largest frame of this [shape] (width to height).
  double _widest(double shape) {
    final (c, s) = (math.cos(turn).abs(), math.sin(turn).abs());
    return math.min(photo.width / (c + s / shape), photo.height / (s + c / shape));
  }

  TurnedFrame frame(double shape) {
    final wide = _widest(shape) / zoom;
    return TurnedFrame(
      Rect.fromCenter(center: middle, width: wide, height: wide / shape),
      turn,
    ).inside(Offset.zero & photo);
  }

  /// As near as a frame [wide] dots across is.
  void near(double wide, double shape) => zoom = (_widest(shape) / wide).clamp(1.0, most);

  void turnTo(double to) {
    final now = nearlyStraight(to);
    if (now != to && turn != now) unawaited(HapticFeedback.selectionClick());
    turn = now;
  }

  void start(ScaleStartDetails at, double shape) =>
      _began = (zoom: zoom, middle: frame(shape).center, turn: turn, from: at.localFocalPoint);

  /// The frame is [across] points wide on the screen.
  void update(ScaleUpdateDetails at, double shape, double across) {
    final (zoom: near, middle: before, turn: turned, :from) = _began;
    zoom = (near * at.scale).clamp(1.0, most);
    if (at.pointerCount > 1) turnTo(turned - at.rotation);
    final now = frame(shape);
    middle = before - now.across((at.localFocalPoint - from) * (now.box.width / across));
  }

  /// With a slider, or a quarter with a button; [onChanged] is called after it.
  Widget row(VoidCallback onChanged) => TurnRow(
    tilt: -tiltOf(turn),
    onStart: () => _straight = turn - tiltOf(turn),
    onTilt: (tilt) {
      turnTo(_straight - tilt);
      onChanged();
    },
    onQuarter: () {
      turnTo(turn - quarterTurn);
      onChanged();
    },
  );
}

/// The part of a photo that's to be seen, from 0 to 1, and how far it's turned on the photo.
({Rect part, double tilt}) partOf(TurnedFrame frame, Size photo) {
  final TurnedFrame(:box, :turn) = frame;
  final part = Rect.fromLTRB(
    box.left / photo.width,
    box.top / photo.height,
    box.right / photo.width,
    box.bottom / photo.height,
  );
  return (
    // A hair over the side can come from counting; what's turned can be further out.
    part: turn == 0 ? part.intersect(const Rect.fromLTRB(0, 0, 1, 1)) : part,
    tilt: math.atan2(math.sin(turn), math.cos(turn)),
  );
}

/// What [frame] has of [photo], lying straight in [to]; as faint as [strength] says.
void paintTurned(
  Canvas canvas,
  ui.Image photo,
  TurnedFrame frame,
  Rect to, {
  double strength = 1,
}) => canvas
  ..save()
  ..clipRect(to)
  ..translate(to.center.dx, to.center.dy)
  ..scale(to.width / frame.box.width, to.height / frame.box.height)
  ..rotate(-frame.turn)
  ..drawImage(
    photo,
    -frame.center,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..color = const Color(0xFF000000).withValues(alpha: strength),
  )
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
