import 'dart:math' as math;
import 'dart:ui';

import 'hand.dart';

/// How a thing goes along when its page is set out otherwise: to its [place], or as large as it
/// is to be there too.
enum Flow { place, all }

/// What lies on a journal page. All of it is measured in millimetres of paper, and nothing
/// changes in place: moving a thing makes another one, so undo is keeping the older list.
sealed class Thing {
  const Thing({required this.id, this.locked = false, this.printed = false, this.flow, this.group});

  final String id;

  /// Can't be moved or rubbed out by accident.
  final bool locked;

  /// Part of the page's skeleton: laid out ahead, to be filled in later.
  final bool printed;

  /// On the page of a planner, of what someone changed: how it goes along when the page is set
  /// out otherwise. Null for what stays where they put it.
  final Flow? flow;

  /// Things with the same one move together.
  final String? group;

  /// The corners of the box around it, clockwise from the top left.
  List<Offset> get corners;

  Rect get bounds {
    final all = corners;
    var (left, top, right, bottom) = (all[0].dx, all[0].dy, all[0].dx, all[0].dy);
    for (final corner in all) {
      left = math.min(left, corner.dx);
      top = math.min(top, corner.dy);
      right = math.max(right, corner.dx);
      bottom = math.max(bottom, corner.dy);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// Taken along from [from] to [to], [scale] times as large and turned by [turn].
  Thing moved(Offset from, Offset to, {double scale = 1, double turn = 0});

  Thing marked({
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
  });

  Map<String, Object?> toJson();

  Map<String, Object?> get _json => {
    'id': id,
    if (locked) 'lock': true,
    if (printed) 'print': true,
    'flow': ?flow?.name,
    'group': ?group,
  };

  /// Null for a kind that this version of the app doesn't know.
  static Thing? fromJson(Map<String, Object?> json) => switch (json['kind']) {
    'tape' => Tape._read(json),
    'sticker' => Sticker._read(json),
    'photo' => Photo._read(json),
    'ink' => Ink._read(json),
    'frame' => Frame._read(json),
    'words' => Words._read(json),
    _ => null,
  };
}

double _short(double value) => (value * 100).roundToDouble() / 100;
List<double> _flat(Iterable<Offset> points) => [
  for (final point in points) ...[_short(point.dx), _short(point.dy)],
];
List<Offset> pointsOf(Object? flat) {
  final all = (flat! as List<Object?>).cast<num>();
  return [
    for (var i = 0; i + 1 < all.length; i += 2) Offset(all[i].toDouble(), all[i + 1].toDouble()),
  ];
}

double _number(Object? value, [double other = 0]) => (value as num?)?.toDouble() ?? other;

/// How [point] moves along with a thing; see [Thing.moved].
Offset carried(Offset point, Offset from, Offset to, double scale, double turn) {
  final (dx, dy) = (point.dx - from.dx, point.dy - from.dy);
  final (cos, sin) = (math.cos(turn) * scale, math.sin(turn) * scale);
  return Offset(to.dx + dx * cos - dy * sin, to.dy + dx * sin + dy * cos);
}

/// How the end of a strip of washi is cut.
enum TapeEnd {
  torn,
  straight,
  slant,

  /// The other way.
  slope,
  ribbon,
  point,
  round,

  /// With pinking shears.
  teeth;

  static TapeEnd named(Object? name) => values.asNameMap()[name] ?? torn;
}

const tornEnds = (TapeEnd.torn, TapeEnd.torn);

/// A strip of washi along a line, as torn off roll [roll].
class Tape extends Thing {
  const Tape({
    required super.id,
    required this.roll,
    required this.width,
    required this.seed,
    required this.line,
    this.ends = tornEnds,
    super.locked,
    super.printed,
    super.flow,
    super.group,
  });

  factory Tape._read(Map<String, Object?> json) => Tape(
    id: json['id']! as String,
    roll: json['roll']! as String,
    width: _number(json['width'], 15),
    seed: (json['seed'] as num?)?.toInt() ?? 1,
    line: pointsOf(json['line']),
    ends: switch (json['ends']) {
      [final first, final last] => (TapeEnd.named(first), TapeEnd.named(last)),
      _ => tornEnds,
    },
    locked: json['lock'] == true,
    printed: json['print'] == true,
    flow: Flow.values.asNameMap()[json['flow']],
    group: json['group'] as String?,
  );

  final String roll;
  final double width;

  /// How its ends are torn.
  final int seed;
  final List<Offset> line;

  /// How it's cut where it begins and where it ends.
  final (TapeEnd, TapeEnd) ends;

  double get length => lengthOf(line);

  Tape _with({
    String? id,
    String? roll,
    double? width,
    List<Offset>? line,
    (TapeEnd, TapeEnd)? ends,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
  }) => Tape(
    id: id ?? this.id,
    roll: roll ?? this.roll,
    width: width ?? this.width,
    seed: seed,
    line: line ?? this.line,
    ends: ends ?? this.ends,
    locked: locked ?? this.locked,
    printed: printed ?? this.printed,
    flow: flow == null ? this.flow : flow(),
    group: group == null ? this.group : group(),
  );

  Tape along(List<Offset> line) => _with(line: line);

  Tape cut((TapeEnd, TapeEnd) ends) => _with(ends: ends);

  Tape widened(double width) => _with(width: width);

  /// The same strip, torn from another roll.
  Tape from(String roll) => _with(roll: roll);

  @override
  List<Offset> get corners {
    var box = Rect.fromCircle(center: line.first, radius: width / 2);
    for (final point in line) {
      box = box.expandToInclude(Rect.fromCircle(center: point, radius: width / 2));
    }
    return [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft];
  }

  @override
  Tape moved(Offset from, Offset to, {double scale = 1, double turn = 0}) => _with(
    width: width * scale,
    line: [for (final point in line) carried(point, from, to, scale, turn)],
  );

  @override
  Tape marked({
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
  }) => _with(id: id, locked: locked, printed: printed, flow: flow, group: group);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'tape',
    ..._json,
    'roll': roll,
    'width': _short(width),
    'seed': seed,
    'line': _flat(line),
    if (ends != tornEnds) 'ends': [ends.$1.name, ends.$2.name],
  };
}

/// Where a thing with a box of its own lies: the middle of it, turned and sized.
class Pose {
  const Pose(this.at, {this.turn = 0, this.scale = 1});

  factory Pose.fromJson(Object? json) {
    final [x, y, turn, scale] = (json! as List<Object?>).cast<num>();
    return Pose(Offset(x.toDouble(), y.toDouble()), turn: turn.toDouble(), scale: scale.toDouble());
  }

  final Offset at;
  final double turn;
  final double scale;

  Pose moved(Offset from, Offset to, double scale, double turn) =>
      Pose(carried(at, from, to, scale, turn), turn: this.turn + turn, scale: this.scale * scale);

  /// A point of the page as a point of the thing, whose middle is zero.
  Offset inside(Offset point) => carried(point, at, Offset.zero, 1 / scale, -turn);

  Offset outside(Offset point) => carried(point, Offset.zero, at, scale, turn);

  List<Object?> toJson() => [
    _short(at.dx),
    _short(at.dy),
    (turn * 10000).roundToDouble() / 10000,
    (scale * 10000).roundToDouble() / 10000,
  ];
}

/// Everything but tape: it has a box, [size] large before its [pose] sizes and turns it.
sealed class Boxed extends Thing {
  const Boxed({
    required super.id,
    required this.pose,
    required this.size,
    super.locked,
    super.printed,
    super.flow,
    super.group,
  });

  final Pose pose;
  final Size size;

  @override
  List<Offset> get corners {
    final (w, h) = (size.width / 2, size.height / 2);
    return [
      for (final (x, y) in [(-w, -h), (w, -h), (w, h), (-w, h)]) pose.outside(Offset(x, y)),
    ];
  }

  Boxed posed(Pose pose) => _with(pose: pose);

  /// The same with another pose, or other marks.
  Boxed _with({
    Pose? pose,
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
  });

  @override
  Boxed moved(Offset from, Offset to, {double scale = 1, double turn = 0}) =>
      _with(pose: pose.moved(from, to, scale, turn));

  @override
  Boxed marked({
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
  }) => _with(id: id, locked: locked, printed: printed, flow: flow, group: group);

  @override
  Map<String, Object?> get _json => {
    ...super._json,
    'pose': pose.toJson(),
    'size': [_short(size.width), _short(size.height)],
  };
}

typedef _Box = ({
  String id,
  Pose pose,
  Size size,
  bool locked,
  bool printed,
  Flow? flow,
  String? group,
});

_Box _box(Map<String, Object?> json) {
  final [w, h] = (json['size']! as List<Object?>).cast<num>();
  return (
    id: json['id']! as String,
    pose: Pose.fromJson(json['pose']),
    size: Size(w.toDouble(), h.toDouble()),
    locked: json['lock'] == true,
    printed: json['print'] == true,
    flow: Flow.values.asNameMap()[json['flow']],
    group: json['group'] as String?,
  );
}

/// A sticker: one that comes with the app, or cut out of a photo.
class Sticker extends Boxed {
  const Sticker({
    required super.id,
    required this.picture,
    required super.pose,
    required super.size,
    this.pale = false,
    super.locked,
    super.printed,
    super.flow,
    super.group,
  });

  factory Sticker._read(Map<String, Object?> json) {
    final box = _box(json);
    return Sticker(
      id: box.id,
      picture: json['picture']! as String,
      pose: box.pose,
      size: box.size,
      pale: json['pale'] == true,
      locked: box.locked,
      printed: box.printed,
      flow: box.flow,
      group: box.group,
    );
  }

  /// Which one of the sticker book.
  final String picture;

  /// In grey: a mood that wasn't chosen.
  final bool pale;

  /// With another [picture], where it is.
  Sticker pictured(String picture) => Sticker(
    id: id,
    picture: picture,
    pose: pose,
    size: size,
    pale: pale,
    locked: locked,
    printed: printed,
    flow: flow,
    group: group,
  );

  @override
  Sticker _with({
    Pose? pose,
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
  }) => Sticker(
    id: id ?? this.id,
    picture: picture,
    pose: pose ?? this.pose,
    size: size,
    pale: pale,
    locked: locked ?? this.locked,
    printed: printed ?? this.printed,
    flow: flow == null ? this.flow : flow(),
    group: group == null ? this.group : group(),
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'sticker',
    ..._json,
    'picture': picture,
    if (pale) 'pale': true,
  };
}

/// How a whole photo lies on the page, and the paper around it in millimetres.
enum PhotoLook {
  print(3, 3, 3),
  polaroid(4, 4, 15),
  taped(3, 6, 3),
  corners(1.6, 1.6, 1.6),
  plain(0, 0, 0),
  round(0, 0, 0);

  const PhotoLook(this.side, this.top, this.bottom);

  final double side;
  final double top;
  final double bottom;

  /// With its edges, for a picture of [inner].
  Size around(Size inner) => Size(inner.width + side * 2, inner.height + top + bottom);

  /// Where the picture is, from the middle of all of it, which is [outer] large.
  Rect within(Size outer) => Rect.fromLTRB(
    side - outer.width / 2,
    top - outer.height / 2,
    outer.width / 2 - side,
    outer.height / 2 - bottom,
  );
}

/// What was cut along: closed lines on a photo, all of which is from 0 to 1. One that lies
/// within another is a hole in it.
typedef Cut = List<List<Offset>>;

/// The edge of what was cut out of a photo, and of the hole it left.
enum PieceEdge { plain, white, torn }

/// What's gone from a photo; its edge is as that of the piece that came out of it.
typedef Hole = ({Cut cut, PieceEdge edge});

List<Hole> _holesFrom(Object? cuts, Object? edges) {
  final all = edges is List<Object?> ? edges : const <Object?>[];
  return [
    if (cuts is List<Object?>)
      for (final (index, one) in cuts.indexed)
        (
          cut: _cutFrom(one),
          edge: PieceEdge.values.asNameMap()[all.elementAtOrNull(index)] ?? PieceEdge.plain,
        ),
  ];
}

List<Object?> _cutOut(Cut cut) => [
  for (final loop in cut)
    [
      for (final point in loop)
        for (final at in [point.dx, point.dy]) (at * 10000).roundToDouble() / 10000,
    ],
];

Cut _cutFrom(Object? json) => [for (final loop in json! as List<Object?>) pointsOf(loop)];

/// A whole photo, or the part of it that was chosen, or a [piece] that was cut out of it. The
/// photo itself never changes: what was cut is only lines on it.
class Photo extends Boxed {
  const Photo({
    required super.id,
    required this.picture,
    required super.pose,
    required super.size,
    this.look = PhotoLook.print,
    this.part = whole,
    this.tilt = 0,
    this.holes = const [],
    this.piece,
    this.edge = PieceEdge.plain,
    super.locked,
    super.printed,
    super.flow,
    super.group,
  });

  factory Photo._read(Map<String, Object?> json) {
    final box = _box(json);
    final part = (json['part'] as List<Object?>?)?.cast<num>();
    return Photo(
      id: box.id,
      picture: json['picture']! as String,
      look: PhotoLook.values.asNameMap()[json['look']] ?? PhotoLook.print,
      part: part == null
          ? whole
          : Rect.fromLTRB(
              part[0].toDouble(),
              part[1].toDouble(),
              part[2].toDouble(),
              part[3].toDouble(),
            ),
      tilt: _number(json['tilt'], 0),
      holes: _holesFrom(json['holes'], json['rims']),
      piece: json['piece'] == null ? null : _cutFrom(json['piece']),
      edge: PieceEdge.values.asNameMap()[json['edge']] ?? PieceEdge.plain,
      pose: box.pose,
      size: box.size,
      locked: box.locked,
      printed: box.printed,
      flow: box.flow,
      group: box.group,
    );
  }

  static const whole = Rect.fromLTRB(0, 0, 1, 1);

  final String picture;
  final PhotoLook look;

  /// What's seen of the photo; all of it is from 0 to 1.
  final Rect part;

  /// How far [part] is turned on the photo, around its middle: a crooked photo lies straight.
  final double tilt;

  /// What was cut out of it: what lies under it is seen there. They stay in their place on the
  /// photo, whatever becomes of it.
  final List<Hole> holes;

  /// When it's only what was cut out of a photo: along these lines, with this [edge].
  final Cut? piece;
  final PieceEdge edge;

  /// The picture itself, without its edges.
  Rect get inner => look.within(size);

  /// Another look or another part, whose height is [ratio] times its width. The picture stays
  /// in its place and as large as it was.
  Photo dressed({PhotoLook? look, Rect? part, double? tilt, double? ratio}) {
    final old = inner;
    final long = old.longestSide;
    final fresh = switch (ratio) {
      null => old.size,
      > 1 => Size(long / ratio, long),
      _ => Size(long, long * ratio),
    };
    final to = look ?? this.look;
    final outer = to.around(fresh);
    return Photo(
      id: id,
      picture: picture,
      look: to,
      part: part ?? this.part,
      tilt: tilt ?? this.tilt,
      holes: holes,
      piece: piece,
      edge: edge,
      pose: Pose(
        pose.outside(old.center - to.within(outer).center),
        turn: pose.turn,
        scale: pose.scale,
      ),
      size: outer,
      locked: locked,
      printed: printed,
      flow: flow,
      group: group,
    );
  }

  /// The same with other holes, or with another edge.
  Photo snipped({List<Hole>? holes, PieceEdge? edge}) => _with(holes: holes, edge: edge);

  @override
  Photo _with({
    Pose? pose,
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
    List<Hole>? holes,
    PieceEdge? edge,
  }) => Photo(
    id: id ?? this.id,
    picture: picture,
    look: look,
    part: part,
    tilt: tilt,
    holes: holes ?? this.holes,
    piece: piece,
    edge: edge ?? this.edge,
    pose: pose ?? this.pose,
    size: size,
    locked: locked ?? this.locked,
    printed: printed ?? this.printed,
    flow: flow == null ? this.flow : flow(),
    group: group == null ? this.group : group(),
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'photo',
    ..._json,
    'picture': picture,
    'look': look.name,
    if (part != whole)
      'part': [
        for (final side in [part.left, part.top, part.right, part.bottom])
          (side * 100000).roundToDouble() / 100000,
      ],
    if (tilt != 0) 'tilt': (tilt * 100000).roundToDouble() / 100000,
    if (holes.isNotEmpty) 'holes': [for (final one in holes) _cutOut(one.cut)],
    if (holes.any((one) => one.edge != PieceEdge.plain))
      'rims': [for (final one in holes) one.edge.name],
    if (piece case final piece?) 'piece': _cutOut(piece),
    if (edge != PieceEdge.plain) 'edge': edge.name,
  };
}

/// What a line is drawn with; [size] is how wide it is, in millimetres.
enum Nib {
  pencil(1.5),
  pen(0.85),
  brush(3.2),
  paint(15),
  marker(5.5),
  fountain(2.6),
  dashes(1.3),
  crayon(3.6),
  neon(1.7),
  soft(6),
  glossy(3.4),

  /// Ink dabbed on, softly and unevenly.
  sponge(16),

  /// A picture or a date in ink; what's on it is [Stroke.print].
  stamp(18),

  /// The even line of a skeleton.
  rule(0.5);

  const Nib(this.size);

  final double size;
}

/// One line drawn in one go.
class Stroke {
  const Stroke({
    required this.nib,
    required this.color,
    required this.size,
    required this.points,
    this.pressures,
    this.flat = 0,
    this.seed = 1,
    this.print,
  });

  factory Stroke.fromJson(Map<String, Object?> json) => Stroke(
    nib: Nib.values.asNameMap()[json['nib']] ?? Nib.pen,
    color: Color(json['color']! as int),
    size: _number(json['size'], 1),
    points: pointsOf(json['points']),
    pressures: switch (json['press']) {
      final List<Object?> all => [for (final one in all) _number(one, 0.5)],
      _ => null,
    },
    flat: _number(json['flat'], 0).clamp(0, 1),
    seed: (json['seed'] as num?)?.toInt() ?? 1,
    print: json['print'] as String?,
  );

  final Nib nib;
  final Color color;

  /// Times the width of the nib.
  final double size;
  final List<Offset> points;

  /// How hard a stylus was pressed at each; null for a finger.
  final List<double>? pressures;

  /// How far a pencil was laid down, 0 to 1: it shades with the side of its lead then.
  final double flat;
  final int seed;

  /// What a stamp shows: the name of a picture, or `bar:` or `round:` and a date.
  final String? print;

  /// The picture of a stamp someone made, that has to come from a file.
  String? get ownPrint => print?.startsWith('stamp_') ?? false ? print : null;

  Stroke coloured(Color color) => Stroke(
    nib: nib,
    color: color,
    size: size,
    points: points,
    pressures: pressures,
    flat: flat,
    seed: seed,
    print: print,
  );

  /// [size] without what a pencil that's laid down adds to it.
  double get chosenSize => size / (1 + 5 * flat);

  Stroke widened(double size) => Stroke(
    nib: nib,
    color: color,
    size: size * (1 + 5 * flat),
    points: points,
    pressures: pressures,
    flat: flat,
    seed: seed,
    print: print,
  );

  /// With something else on the stamp.
  Stroke printed(String print) => Stroke(
    nib: nib,
    color: color,
    size: size,
    points: points,
    pressures: pressures,
    flat: flat,
    seed: seed,
    print: print,
  );

  double get width => nib.size * size;

  /// Its first [count] points.
  Stroke upTo(int count) => Stroke(
    nib: nib,
    color: color,
    size: size,
    points: points.sublist(0, math.min(count, points.length)),
    pressures: pressures?.sublist(0, math.min(count, pressures!.length)),
    flat: flat,
    seed: seed,
    print: print,
  );

  Stroke shifted(Offset by) => Stroke(
    nib: nib,
    color: color,
    size: size,
    points: [for (final point in points) point + by],
    pressures: pressures,
    flat: flat,
    seed: seed,
    print: print,
  );

  Rect get bounds {
    var box = Rect.fromCircle(center: points.first, radius: width / 2);
    for (final point in points) {
      box = box.expandToInclude(Rect.fromCircle(center: point, radius: width / 2));
    }
    return box;
  }

  bool touches(Offset point, double near) => distanceTo(points, point) < width / 2 + near;

  Map<String, Object?> toJson() => {
    'nib': nib.name,
    'color': color.toARGB32(),
    'size': _short(size),
    'points': _flat(points),
    if (pressures case final pressures?) 'press': [for (final one in pressures) _short(one)],
    if (flat > 0) 'flat': _short(flat),
    'seed': seed,
    'print': ?print,
  };
}

/// Lines drawn one right after another: a word, a doodle.
class Ink extends Boxed {
  const Ink({
    required super.id,
    required this.strokes,
    required super.pose,
    required super.size,
    super.locked,
    super.printed,
    super.flow,
    super.group,
  });

  /// From [strokes] drawn on the page itself.
  factory Ink.drawn(String id, List<Stroke> strokes) {
    var box = strokes.first.bounds;
    for (final stroke in strokes) {
      box = box.expandToInclude(stroke.bounds);
    }
    return Ink(
      id: id,
      strokes: [for (final stroke in strokes) stroke.shifted(-box.center)],
      pose: Pose(box.center),
      size: box.size,
    );
  }

  factory Ink._read(Map<String, Object?> json) {
    final box = _box(json);
    return Ink(
      id: box.id,
      strokes: _strokes(json['strokes']),
      pose: box.pose,
      size: box.size,
      locked: box.locked,
      printed: box.printed,
      flow: box.flow,
      group: box.group,
    );
  }

  static List<Stroke> _strokes(Object? json) => [
    for (final stroke in json as List<Object?>? ?? const [])
      Stroke.fromJson(stroke! as Map<String, Object?>),
  ];

  final List<Stroke> strokes;

  /// Whether it's still as it was drawn, never turned or sized.
  bool get isDrawn => pose.turn == 0 && pose.scale == 1;

  /// The lines where they lie on the page, if it was never turned or sized.
  List<Stroke> get onPage => [for (final stroke in strokes) stroke.shifted(pose.at)];

  /// With lines [size] times as wide as their nib.
  Ink widened(double size) {
    double most(List<Stroke> all) => all.fold(0, (most, one) => math.max(most, one.width));
    final wider = [for (final stroke in strokes) stroke.widened(size)];
    final more = most(wider) - most(strokes);
    return keeping(wider, size: Size(this.size.width + more, this.size.height + more));
  }

  Ink keeping(List<Stroke> strokes, {Size? size}) => Ink(
    id: id,
    strokes: strokes,
    pose: pose,
    size: size ?? this.size,
    locked: locked,
    printed: printed,
    flow: flow,
    group: group,
  );

  @override
  Ink _with({
    Pose? pose,
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
  }) => Ink(
    id: id ?? this.id,
    strokes: strokes,
    pose: pose ?? this.pose,
    size: size,
    locked: locked ?? this.locked,
    printed: printed ?? this.printed,
    flow: flow == null ? this.flow : flow(),
    group: group == null ? this.group : group(),
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'ink',
    ..._json,
    'strokes': [for (final stroke in strokes) stroke.toJson()],
  };
}

/// The forms a [Frame] can have.
enum FrameForm {
  box,
  circle,
  heart,
  star,
  cloud,
  banner,
  tag,
  bubble,
  arrow,
  flower,
  ticket,
  stamp,
  burst,
  moon,
  drop,
  leaf,
  triangle,
  diamond,
  hexagon;

  /// As it's put on the page, in millimetres.
  Size get size => switch (this) {
    cloud => const Size(48, 32),
    banner || ticket => const Size(56, 22),
    tag => const Size(46, 24),
    bubble => const Size(46, 36),
    arrow => const Size(46, 24),
    stamp => const Size(36, 42),
    drop => const Size(28, 38),
    leaf => const Size(44, 24),
    moon => const Size(34, 40),
    _ => const Size(40, 38),
  };
}

/// Which way one colour goes over into another.
enum Lean { down, across, slant, round }

/// From the colour of a shape to another one.
typedef Blend = ({Color to, Lean lean});

/// [color] as it fills what has a line of it around.
Color lighter(Color color) => Color.lerp(color, const Color(0xFFFFFFFF), 0.7)!;

/// A box or another form, with a [line] around it, [filled] or both.
class Frame extends Boxed {
  const Frame({
    required super.id,
    required super.pose,
    required super.size,
    this.form = FrameForm.box,
    this.line,
    this.filled,
    this.blend,
    this.drawn,
    this.corner = softCorner,
    this.square = 0,
    this.wide = thinLine,
    super.locked,
    super.printed,
    super.flow,
    super.group,
  });

  factory Frame._read(Map<String, Object?> json) {
    final box = _box(json);
    Color? color(String key) => switch (json[key]) {
      final int value => Color(value),
      _ => null,
    };
    return Frame(
      id: box.id,
      pose: box.pose,
      size: box.size,
      form: FrameForm.values.asNameMap()[json['form']] ?? FrameForm.box,
      line: color('line'),
      filled: color('fill'),
      blend: switch ((color('blend'), Lean.values.asNameMap()[json['lean']])) {
        (final Color to, final Lean lean) => (to: to, lean: lean),
        _ => null,
      },
      drawn: json['drawn'] == null ? null : pointsOf(json['drawn']),
      corner: _number(json['corner'], softCorner),
      square: _number(json['square'], 0).round() & allSquare,
      wide: _number(json['wide'], thinLine),
      locked: box.locked,
      printed: box.printed,
      flow: box.flow,
      group: box.group,
    );
  }

  final FrameForm form;
  final Color? line;
  final Color? filled;
  final Blend? blend;

  /// The outline of one drawn by hand, instead of [form]: in hundredths of its size, from
  /// its middle.
  final List<Offset>? drawn;

  /// [drawn] as large as it is.
  List<Offset>? get outline => drawn == null
      ? null
      : [
          for (final point in drawn!)
            Offset(point.dx * size.width / 100, point.dy * size.height / 100),
        ];

  /// How round the corners of a box are.
  final double corner;
  static const softCorner = 1.6;

  /// How round they are when a side of the box is one half circle, however large it is.
  static const wholeCorner = 500.0;

  /// The corners of a box that aren't rounded: 1, 2, 4 and 8, clockwise from the upper left,
  /// added up.
  final int square;
  static const allSquare = 15;

  /// It's a box, and not one drawn by hand: its corners can be set.
  bool get isBox => form == FrameForm.box && drawn == null;

  /// Whether the corner [at] is rounded, counted clockwise from the upper left.
  bool rounded(int at) => corner > 0.05 && square & (1 << at) == 0;

  /// How wide [line] is on the page, however large the shape is pulled.
  final double wide;
  static const thinLine = 0.6;

  Frame coloured({
    Color? Function()? line,
    Color? Function()? filled,
    Blend? Function()? blend,
    double? wide,
  }) => _with(line: line, filled: filled, blend: blend, wide: wide);

  /// The same one, longer or wider: its line stays as wide, its corners as round.
  Frame sized(Size size, Pose pose) => _with(size: size, pose: pose);

  Frame cornered(double corner, int square) => _with(corner: corner, square: square);

  @override
  Frame _with({
    Pose? pose,
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
    Size? size,
    Color? Function()? line,
    Color? Function()? filled,
    Blend? Function()? blend,
    double? wide,
    double? corner,
    int? square,
  }) => Frame(
    id: id ?? this.id,
    pose: pose ?? this.pose,
    size: size ?? this.size,
    form: form,
    line: line == null ? this.line : line(),
    filled: filled == null ? this.filled : filled(),
    blend: blend == null ? this.blend : blend(),
    drawn: drawn,
    corner: corner ?? this.corner,
    square: square ?? this.square,
    wide: wide ?? this.wide,
    locked: locked ?? this.locked,
    printed: printed ?? this.printed,
    flow: flow == null ? this.flow : flow(),
    group: group == null ? this.group : group(),
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'frame',
    ..._json,
    'form': form.name,
    if (line case final line?) 'line': line.toARGB32(),
    if (filled case final filled?) 'fill': filled.toARGB32(),
    if (blend case final blend?) ...{'blend': blend.to.toARGB32(), 'lean': blend.lean.name},
    if (drawn case final drawn?) 'drawn': _flat(drawn),
    'corner': _short(corner),
    if (square != 0) 'square': square,
    if (wide != thinLine) 'wide': _short(wide),
  };
}

/// How typed words look.
class WordStyle {
  const WordStyle({
    this.font = 'Caveat',
    this.size = 8,
    this.color = const Color(0xFF2B211B),
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.align = TextAlign.left,
    this.rows = 1.2,
    this.spacing = 0,
    this.opacity = 1,
    this.edge = 0,
    this.edgeColor = const Color(0xFFFFFFFF),
    this.shadow = Shade.none,
    this.shadowColor = const Color(0xFF84492A),
    this.back = Backing.none,
    this.backColor = const Color(0xFFFFE5A6),
    this.solid = false,
  });

  factory WordStyle.fromJson(Map<String, Object?> json) => WordStyle(
    font: json['font'] as String? ?? 'Caveat',
    size: _number(json['letters'], 8),
    color: Color(json['color'] as int? ?? 0xFF2B211B),
    bold: json['bold'] == true,
    italic: json['italic'] == true,
    underline: json['underline'] == true,
    strike: json['strike'] == true,
    align: TextAlign.values.asNameMap()[json['align']] ?? TextAlign.left,
    rows: _number(json['rows'], 1.2),
    spacing: _number(json['spacing'], 0),
    opacity: _number(json['opacity'], 1),
    edge: _number(json['edge'], 0),
    edgeColor: Color(json['edgeColor'] as int? ?? 0xFFFFFFFF),
    shadow: Shade.values.asNameMap()[json['shadow']] ?? Shade.none,
    shadowColor: Color(json['shadowColor'] as int? ?? 0xFF84492A),
    back: Backing.values.asNameMap()[json['back']] ?? Backing.none,
    backColor: Color(json['backColor'] as int? ?? 0xFFFFE5A6),
    solid: json['solid'] == true,
  );

  final String font;

  /// Of the letters, in millimetres.
  final double size;
  final Color color;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final TextAlign align;

  /// From one row to the next, in letter sizes.
  final double rows;

  /// More room between letters, in letter sizes.
  final double spacing;
  final double opacity;

  /// How wide the line around the letters is, in letter sizes; 0 for none.
  final double edge;
  final Color edgeColor;
  final Shade shadow;
  final Color shadowColor;
  final Backing back;
  final Color backColor;

  /// Handwriting is in this [color], whatever it was written in.
  final bool solid;

  WordStyle copyWith({
    String? font,
    double? size,
    Color? color,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    TextAlign? align,
    double? rows,
    double? spacing,
    double? opacity,
    double? edge,
    Color? edgeColor,
    Shade? shadow,
    Color? shadowColor,
    Backing? back,
    Color? backColor,
    bool? solid,
  }) => WordStyle(
    font: font ?? this.font,
    size: size ?? this.size,
    color: color ?? this.color,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    strike: strike ?? this.strike,
    align: align ?? this.align,
    rows: rows ?? this.rows,
    spacing: spacing ?? this.spacing,
    opacity: opacity ?? this.opacity,
    edge: edge ?? this.edge,
    edgeColor: edgeColor ?? this.edgeColor,
    shadow: shadow ?? this.shadow,
    shadowColor: shadowColor ?? this.shadowColor,
    back: back ?? this.back,
    backColor: backColor ?? this.backColor,
    solid: solid ?? this.solid,
  );

  Map<String, Object?> toJson() => {
    'font': font,
    'letters': _short(size),
    'color': color.toARGB32(),
    if (bold) 'bold': true,
    if (italic) 'italic': true,
    if (underline) 'underline': true,
    if (strike) 'strike': true,
    'align': align.name,
    'rows': _short(rows),
    if (spacing != 0) 'spacing': spacing,
    if (opacity != 1) 'opacity': opacity,
    if (edge > 0) ...{'edge': edge, 'edgeColor': edgeColor.toARGB32()},
    if (shadow != Shade.none) ...{'shadow': shadow.name, 'shadowColor': shadowColor.toARGB32()},
    if (back != Backing.none) ...{'back': back.name, 'backColor': backColor.toARGB32()},
    if (solid) 'solid': true,
  };
}

/// The shadow of letters: blurred, a hard one beside them, or light all around.
enum Shade { none, soft, hard, glow }

/// What letters lie on: a label around all of them, or a marker drawn over each row.
enum Backing { none, label, marker }

/// Typed words, in rows as typed; one too long for the box runs on in the next.
class Words extends Boxed {
  const Words({
    required super.id,
    required this.text,
    required this.style,
    required super.pose,
    required super.size,
    this.fitted = true,
    this.hand,
    super.locked,
    super.printed,
    super.flow,
    super.group,
  });

  factory Words._read(Map<String, Object?> json) {
    final box = _box(json);
    return Words(
      id: box.id,
      text: json['text'] as String? ?? '',
      style: WordStyle.fromJson(json['style'] as Map<String, Object?>? ?? const {}),
      pose: box.pose,
      size: box.size,
      fitted: json['fitted'] != false,
      hand: Hand.read(json['hand']),
      locked: box.locked,
      printed: box.printed,
      flow: box.flow,
      group: box.group,
    );
  }

  final String text;
  final WordStyle style;

  /// The box is as wide as the words; not any more once someone made it another width.
  final bool fitted;

  /// How they were written by hand: that's what is seen then, and [text] is what was read in it.
  final Hand? hand;

  Words changed({
    String? text,
    WordStyle? style,
    Size? size,
    Pose? pose,
    bool? fitted,
    Hand? Function()? hand,
  }) => Words(
    id: id,
    text: text ?? this.text,
    style: style ?? this.style,
    pose: pose ?? this.pose,
    size: size ?? this.size,
    fitted: fitted ?? this.fitted,
    hand: hand == null ? this.hand : hand(),
    locked: locked,
    printed: printed,
    flow: flow,
    group: group,
  );

  @override
  Words _with({
    Pose? pose,
    String? id,
    bool? locked,
    bool? printed,
    Flow? Function()? flow,
    String? Function()? group,
  }) => Words(
    id: id ?? this.id,
    text: text,
    style: style,
    pose: pose ?? this.pose,
    size: size,
    fitted: fitted,
    hand: hand,
    locked: locked ?? this.locked,
    printed: printed ?? this.printed,
    flow: flow == null ? this.flow : flow(),
    group: group == null ? this.group : group(),
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'words',
    ..._json,
    'text': text,
    'style': style.toJson(),
    if (!fitted) 'fitted': false,
    'hand': ?hand?.json,
  };
}

// ---- lines

double lengthOf(List<Offset> line) {
  var length = 0.0;
  for (var i = 1; i < line.length; i++) {
    length += (line[i] - line[i - 1]).distance;
  }
  return length;
}

/// The first [length] of [line].
List<Offset> cutLine(List<Offset> line, double length) {
  final cut = [line.first];
  var done = 0.0;
  for (var i = 1; i < line.length; i++) {
    final step = (line[i] - line[i - 1]).distance;
    if (done + step >= length) {
      return cut..add(Offset.lerp(line[i - 1], line[i], step == 0 ? 0 : (length - done) / step)!);
    }
    done += step;
    cut.add(line[i]);
  }
  return cut;
}

/// How far [point] is from [line].
double distanceTo(List<Offset> line, Offset point) {
  if (line.length == 1) return (line.first - point).distance;
  var nearest = double.infinity;
  for (var i = 1; i < line.length; i++) {
    final (a, b) = (line[i - 1], line[i]);
    final way = b - a;
    final t = way.distanceSquared == 0
        ? 0.0
        : (((point.dx - a.dx) * way.dx + (point.dy - a.dy) * way.dy) / way.distanceSquared).clamp(
            0.0,
            1.0,
          );
    nearest = math.min(nearest, (a + way * t - point).distance);
  }
  return nearest;
}

/// [line] without the shake of a hand: evenly spaced points, each between its neighbours.
List<Offset> smoothLine(List<Offset> line, {double step = 1.2, int rounds = 3}) {
  if (line.length < 3) return line;
  final length = lengthOf(line);
  if (length < step * 3) return [line.first, line.last];
  final count = math.max(3, (length / step).round());
  var even = <Offset>[line.first];
  var at = 1;
  var done = 0.0;
  for (var i = 1; i < count; i++) {
    final goal = length * i / count;
    while (at < line.length - 1 && done + (line[at] - line[at - 1]).distance < goal) {
      done += (line[at] - line[at - 1]).distance;
      at++;
    }
    final part = (line[at] - line[at - 1]).distance;
    even.add(Offset.lerp(line[at - 1], line[at], part == 0 ? 0 : (goal - done) / part)!);
  }
  even.add(line.last);
  for (var round = 0; round < rounds; round++) {
    even = [
      even.first,
      for (var i = 1; i < even.length - 1; i++) (even[i - 1] + even[i] * 2 + even[i + 1]) / 4,
      even.last,
    ];
  }
  return even;
}

/// [line] with no bend sharper than tape [width] wide can take.
List<Offset> easedLine(List<Offset> line, double width) {
  final reach = math.max(2, (width / 6).round());
  if (line.length < reach * 2 + 3) return line;
  var eased = line;
  for (var round = 0; round < 60; round++) {
    var sharp = false;
    final next = [...eased];
    for (var i = 1; i < eased.length - 1; i++) {
      final near = math.min(reach, math.min(i, eased.length - 1 - i));
      final (a, b, c) = (eased[i - near], eased[i], eased[i + near]);
      final bend = _turnBetween((b - a).direction, (c - b).direction).abs();
      if (bend > 0.02 && ((b - a).distance + (c - b).distance) / 2 / bend < width * 0.6) {
        sharp = true;
        next[i] = b * 0.4 + (a + c) * 0.3;
      }
    }
    eased = next;
    if (!sharp) break;
  }
  return eased;
}

double _turnBetween(double a, double b) => math.atan2(math.sin(b - a), math.cos(b - a));

/// Which way [line] goes at its point [index].
double directionAt(List<Offset> line, int index) =>
    (line[math.min(line.length - 1, index + 1)] - line[math.max(0, index - 1)]).direction;

/// A loop drawn by hand without the shaking of the hand.
List<Offset> smoothLoop(List<Offset> loop) {
  if (loop.length < 4) return loop;
  var around = _evened(loop);
  for (var round = 0; round < 2; round++) {
    around = [
      for (var i = 0; i < around.length; i++)
        (around[(i - 1) % around.length] + around[i] * 2 + around[(i + 1) % around.length]) / 4,
    ];
  }
  return around;
}

/// [loop] with 72 points at the same distance from each other.
List<Offset> _evened(List<Offset> loop) {
  const count = 72;
  final closed = [...loop, loop.first];
  final length = lengthOf(closed);
  if (length == 0) return loop;
  final out = <Offset>[];
  var (at, done) = (1, 0.0);
  for (var i = 0; i < count; i++) {
    final goal = length * i / count;
    while (at < closed.length - 1 && done + (closed[at] - closed[at - 1]).distance < goal) {
      done += (closed[at] - closed[at - 1]).distance;
      at++;
    }
    final part = (closed[at] - closed[at - 1]).distance;
    out.add(Offset.lerp(closed[at - 1], closed[at], part == 0 ? 0 : (goal - done) / part)!);
  }
  return out;
}

/// What was meant by [loop]: a circle, a box, or a form with straight sides.
List<Offset> neatLoop(List<Offset> loop) {
  final around = _evened(loop);
  var box = Rect.fromPoints(around.first, around.first);
  for (final point in around) {
    box = box.expandToInclude(Rect.fromPoints(point, point));
  }
  if (box.width < 1 || box.height < 1) return loop;
  // How far every point is from the middle, if the box were a circle of 1.
  final off = around.map((point) {
    final spot = point - box.center;
    return (Offset(spot.dx / box.width * 2, spot.dy / box.height * 2).distance - 1).abs();
  });
  if (off.reduce((a, b) => a + b) / around.length < 0.07) {
    // Nearly as wide as high is a circle.
    final round = (box.width / box.height - 1).abs() < 0.15;
    final side = (box.width + box.height) / 2;
    final fair = round ? Rect.fromCenter(center: box.center, width: side, height: side) : box;
    return [
      for (var i = 0; i < 72; i++)
        fair.center +
            Offset(
              math.cos(i * math.pi / 36) * fair.width / 2,
              math.sin(i * math.pi / 36) * fair.height / 2,
            ),
    ];
  }
  // Its corners: the two farthest apart, and what sticks out between them.
  var (from, to) = (0, 0);
  for (var i = 0; i < around.length; i++) {
    for (var j = i + 1; j < around.length; j++) {
      if ((around[i] - around[j]).distance > (around[from] - around[to]).distance) {
        (from, to) = (i, j);
      }
    }
  }
  final near = box.longestSide * 0.085;
  List<Offset> bends(List<Offset> part) {
    if (part.length < 3) return const [];
    var (most, at) = (0.0, 0);
    for (var i = 1; i < part.length - 1; i++) {
      final far = distanceTo([part.first, part.last], part[i]);
      if (far > most) (most, at) = (far, i);
    }
    if (most < near) return const [];
    return [...bends(part.sublist(0, at + 1)), part[at], ...bends(part.sublist(at))];
  }

  final corners = [
    around[from],
    ...bends(around.sublist(from, to + 1)),
    around[to],
    ...bends([...around.sublist(to), ...around.sublist(0, from + 1)]),
  ];
  if (corners.length < 3) return smoothLoop(loop);
  final edges = [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft];
  final straight =
      corners.length == 4 &&
      corners.every(
        (corner) => edges.any((edge) => (edge - corner).distance < box.longestSide * 0.16),
      );
  return straight ? edges : corners;
}
