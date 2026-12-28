import '../../ui/packs/motif.dart';
import '../../ui/packs/pack.dart';

import 'dart:math' as math;
import 'dart:ui' show Color, Offset;

import 'things.dart' show FrameForm;

/// The washi and stickers there are to decorate with: those of the washi packs.
class Roll {
  const Roll(this.id, this.name, this.tape);

  final String id;
  final String name;
  final PackTape tape;
}

/// The packs in the drawer, the ones for any day first.
final List<WashiPack> _packs = [
  ...WashiPack.all.where((pack) => pack.group == PackGroup.anyDay),
  ...WashiPack.all.where((pack) => pack.group != PackGroup.anyDay),
];

/// Those that never run out, for everyone: plain ones that go with anything.
const endlessRolls = {'/2', '/3'};

/// A roll is known by its pack and its place in it, like `sakura/2`; the everyday ones `/2`.
/// The endless ones first.
final List<Roll> allRolls = () {
  final all = [
    for (final pack in _packs)
      for (final (index, tape) in pack.tapes.indexed) Roll('${pack.id}/$index', pack.label, tape),
  ];
  return [
    ...all.where((roll) => endlessRolls.contains(roll.id)),
    ...all.where((roll) => !endlessRolls.contains(roll.id)),
  ];
}();

final _tapes = {for (final roll in allRolls) roll.id: roll.tape};

PackTape tapeOf(String id) =>
    _tapes[id] ??
    switch (washiOf(id)) {
      final own? => PackTape(own.color, const Motif([]), const Color(0xFFFFFFFF)),
      _ => WashiPack.everyday.tapes.first,
    };

/// How the pictures on a washi of one's own lie along it.
enum Lay { straight, zigzag, tilted }

/// A shape in a colour, which goes on washi as stickers do, by a name like theirs.
String shapeId(FrameForm form, Color color) =>
    'shape/${form.name}/${color.toARGB32().toRadixString(16).padLeft(8, '0')}';

(FrameForm, Color)? shapeOf(String id) {
  final parts = id.split('/');
  if (parts.length != 3 || parts.first != 'shape') return null;
  final (form, color) = (FrameForm.values.asNameMap()[parts[1]], int.tryParse(parts[2], radix: 16));
  return form == null || color == null ? null : (form, Color(color));
}

/// What can be printed all over a washi of one's own, under the stickers.
enum Weave { checks, gingham, grid, stripes, lines, slanted, dots, triangles }

/// A [weave] in [colors] on the colour of the tape, with [rows] of it across the strip.
class WashiPrint {
  const WashiPrint(this.weave, this.colors, {this.rows = 3});

  static WashiPrint? fromJson(Object? json) {
    if (json is! Map) return null;
    final weave = Weave.values.asNameMap()[json['weave']];
    final colors = [
      if (json['colors'] case final List<Object?> all)
        for (final one in all.whereType<int>()) Color(one),
    ];
    if (weave == null || colors.isEmpty) return null;
    final rows = json['rows'];
    return WashiPrint(weave, colors, rows: rows is num ? rows.toInt().clamp(1, mostRows) : 3);
  }

  static const mostRows = 8;
  static const mostColors = 4;

  final Weave weave;
  final List<Color> colors;
  final int rows;

  WashiPrint but({Weave? weave, List<Color>? colors, int? rows}) =>
      WashiPrint(weave ?? this.weave, colors ?? this.colors, rows: rows ?? this.rows);

  Map<String, Object?> toJson() => {
    'weave': weave.name,
    'colors': [for (final color in colors) color.toARGB32()],
    'rows': rows,
  };
}

/// One sticker on a washi of one's own, where someone put it. All in widths of the strip.
class WashiSpot {
  const WashiSpot(this.picture, this.at, {this.size = 0.8, this.turn = 0});

  factory WashiSpot.fromJson(Map<String, Object?> json) => WashiSpot(
    json['picture']! as String,
    Offset((json['x']! as num).toDouble(), (json['y']! as num).toDouble()),
    size: (json['size']! as num).toDouble(),
    turn: (json['turn'] as num? ?? 0).toDouble(),
  );

  static const least = 0.2;
  static const most = 2.0;

  /// How long the piece of washi is that they're put on: after it the same piece comes again.
  static const piece = 4.0;

  final String picture;

  /// Its middle: along the strip, and across from the middle of it. At 0.5 half of it is cut off.
  final Offset at;

  /// Of its longest side.
  final double size;
  final double turn;

  WashiSpot but({Offset? at, double? size, double? turn}) =>
      WashiSpot(picture, at ?? this.at, size: size ?? this.size, turn: turn ?? this.turn);

  /// The same, of a size that can be used, and with some of it still on the strip.
  WashiSpot get kept {
    final size = this.size.clamp(least, most);
    final edge = 0.5 + size * 0.3;
    return WashiSpot(
      picture,
      Offset(at.dx.clamp(0, piece), at.dy.clamp(-edge, edge)),
      size: size,
      turn: math.atan2(math.sin(turn), math.cos(turn)),
    );
  }

  Map<String, Object?> toJson() => {
    'picture': picture,
    'x': at.dx,
    'y': at.dy,
    'size': size,
    if (turn != 0) 'turn': turn,
  };
}

/// Washi someone made: any number of stickers, one after another along the strip.
class OwnWashi {
  const OwnWashi({
    required this.id,
    required this.color,
    required this.pictures,
    this.size = 0.8,
    this.gap = 0.15,
    this.lay = Lay.straight,
    this.spots = const [],
    this.print,
    this.shift = 0,
  });

  factory OwnWashi.fromJson(Map<String, Object?> json) => OwnWashi(
    id: json['id']! as String,
    color: Color(json['color']! as int),
    pictures: [...(json['pictures']! as List<Object?>).cast<String>()],
    size: (json['size']! as num).toDouble(),
    gap: (json['gap']! as num).toDouble(),
    lay: Lay.values.asNameMap()[json['lay']] ?? Lay.straight,
    spots: [
      for (final spot in json['spots'] as List<Object?>? ?? const [])
        WashiSpot.fromJson((spot! as Map).cast<String, Object?>()),
    ],
    print: WashiPrint.fromJson(json['print']),
  );

  final String id;
  final Color color;
  final List<String> pictures;

  /// Of a picture, and of the space after it, to the width of the strip.
  final double size;
  final double gap;
  final Lay lay;

  /// Where each lies when someone put them there, on a piece of the strip; none when they
  /// lie by [lay].
  final List<WashiSpot> spots;

  /// Under the stickers, all over the strip; plain without.
  final WashiPrint? print;

  /// How far along the print the strip begins, in widths of it: only while it's being made.
  final double shift;

  OwnWashi shiftedBy(double shift) => OwnWashi(
    id: id,
    color: color,
    pictures: pictures,
    size: size,
    gap: gap,
    lay: lay,
    spots: spots,
    print: print,
    shift: shift,
  );

  bool get byHand => spots.isNotEmpty;

  /// Where the stickers lie, by hand or not. After `repeat` widths of the strip it begins
  /// again.
  ({List<WashiSpot> spots, double repeat}) get laid {
    if (byHand) return (spots: spots, repeat: WashiSpot.piece);
    final step = size + gap;
    // One goes up and the next down, also when it begins again.
    final count = pictures.length * (lay != Lay.straight && pictures.length.isOdd ? 2 : 1);
    return (
      spots: [
        for (var i = 0; i < count; i++)
          WashiSpot(
            pictures[i % pictures.length],
            Offset((i + 0.5) * step, lay == Lay.zigzag ? (i.isEven ? -0.13 : 0.13) : 0),
            size: size,
            turn: lay == Lay.tilted ? (i.isEven ? -0.26 : 0.26) : 0,
          ),
      ],
      repeat: count * step,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'color': color.toARGB32(),
    'pictures': pictures,
    'size': size,
    'gap': gap,
    'lay': lay.name,
    if (print case final print?) 'print': print.toJson(),
    if (byHand) 'spots': [for (final spot in spots) spot.toJson()],
  };
}

/// Those of the shelf that's open, by the id of their roll.
final Map<String, OwnWashi> ownWashi = {};

/// Those on pages of others, while they're looked at.
final Map<String, OwnWashi> othersWashi = {};

OwnWashi? washiOf(String roll) => ownWashi[roll] ?? othersWashi[roll];

/// The packs that have washi or stickers, with their ids.
List<(String, List<Roll>)> get rollsByPack => [
  for (final pack in _packs)
    (pack.label, [...allRolls.where((roll) => roll.id.startsWith('${pack.id}/'))]),
];

/// Every sticker that comes with the app once, though more packs have it.
final List<String> allStickers = {
  for (final MapEntry(key: id, value: look) in motifStickers.entries.toList().reversed) look: id,
}.values.toList().reversed.toList();

/// The same, by the pack they come from.
List<(String, List<String>)> get stickersByPack => [
  for (final pack in _packs)
    (pack.label, [...allStickers.where((id) => id.startsWith('${pack.id}/'))]),
];

/// The stickers that come with the app: what's on the paper of the packs.
final Map<String, (Motif, Color)> motifStickers = {
  for (final pack in _packs)
    for (final (index, sticker) in pack.stickers.indexed) '${pack.id}/$index': sticker,
};
