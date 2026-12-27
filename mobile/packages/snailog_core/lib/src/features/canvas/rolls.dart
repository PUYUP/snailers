import '../../ui/packs/motif.dart';
import '../../ui/packs/pack.dart';

import 'dart:ui' show Color;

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

PackTape tapeOf(String id) => _tapes[id] ?? WashiPack.everyday.tapes.first;

/// The stickers that come with the app: what's on the paper of the packs.
final Map<String, (Motif, Color)> motifStickers = {
  for (final pack in _packs)
    for (final (index, sticker) in pack.stickers.indexed) '${pack.id}/$index': sticker,
};
