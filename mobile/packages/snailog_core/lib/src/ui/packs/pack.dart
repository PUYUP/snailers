import 'package:material_ui/material_ui.dart';

import '../../theme/palette.dart';
import 'motif.dart';
import 'motifs.dart';
import '../../i18n/tr.dart';

/// How the packs are sorted on their page.
enum PackGroup {
  anyDay('any day'),
  holidays('holidays'),
  culture('culture'),
  forSomeone('for someone'),
  throughTheYear('through the year');

  const PackGroup(this._label);

  final String _label;
  String get label => tr(_label);
}

/// One roll of a pack: its colour, and what's printed on it.
@immutable
class PackTape {
  const PackTape(this.color, this.motif, this.ink);

  final Color color;
  final Motif motif;
  final Color ink;

  @override
  bool operator ==(Object other) =>
      other is PackTape && other.color == color && other.motif == motif && other.ink == ink;

  @override
  int get hashCode => Object.hash(color, motif, ink);
}

/// Washi and paper that belong together. A creation is dressed in one and keeps it. To add
/// one: draw its motifs (`motifs.dart`) and put it in [all]; its days go in `moments.dart`.
/// No sacred words, figures or symbols, and no brands.
@immutable
class WashiPack {
  const WashiPack._({
    required this.id,
    required this._label,
    required this.group,
    required this.paper,
    required this.tapes,
    required this.motif,
    required this.ink,
    required this.stickers,
    this.free = false,
  });

  /// What the server keeps; [everyday]'s is empty. Never changes.
  final String id;
  final String _label;
  String get label => tr(_label);
  final PackGroup group;
  final Color paper;

  /// Four.
  final List<PackTape> tapes;

  /// Hardly there on the paper, in [ink].
  final Motif motif;
  final Color ink;
  final List<(Motif, Color)> stickers;

  /// For everyone, always. The others come with snailog PRO, or are free on their days.
  final bool free;

  bool get isEveryday => id.isEmpty;

  /// Everyday is the app's own look, in the colours chosen for the app. The others have
  /// theirs.
  Color _dyed(BuildContext context, Color color) => isEveryday ? color.of(context) : color;

  Color paperOf(BuildContext context) => _dyed(context, paper);

  List<PackTape> tapesOf(BuildContext context) => [
    for (final tape in tapes) PackTape(_dyed(context, tape.color), tape.motif, tape.ink),
  ];

  /// The one called [id]. One from a newer version of the app looks like every day here.
  static WashiPack of(String id) => all.firstWhere((pack) => pack.id == id, orElse: () => everyday);

  static final WashiPack everyday = all.first;

  static const all = [
    WashiPack._(
      id: '',
      label: 'Everyday',
      group: PackGroup.anyDay,
      free: true,
      paper: Color(0xFFFFE5A6),
      tapes: [
        PackTape(Color(0xFFF2937E), heartMotif, Color(0xB8FFFFFF)),
        PackTape(Color(0xFFF5B63F), zigzagMotif, Color(0xB8FFFFFF)),
        PackTape(Color(0xFFA08BE0), dotsMotif, Color(0xB8FFFFFF)),
        PackTape(Color(0xFF6FAFB8), stripesMotif, Color(0xB8FFFFFF)),
      ],
      motif: heartMotif,
      ink: Color(0xFFD9574A),
      stickers: [(heartMotif, Color(0xFFD9574A)), (starMotif, Color(0xFFE0A02C))],
    ),
    WashiPack._(
      id: 'cafe',
      label: 'Café',
      group: PackGroup.anyDay,
      free: true,
      paper: Color(0xFFEBD9C3),
      tapes: [
        PackTape(Color(0xFFF3E3CD), cupMotif, Color(0xFF8A5A3A)),
        PackTape(Color(0xFFB98A5E), beanMotif, Color(0xFF5A3520)),
        PackTape(Color(0xFFFFF6E8), linesMotif, Color(0xFFC98B5E)),
        PackTape(Color(0xFF8C5C40), dotsMotif, Color(0xFFF3E3CD)),
      ],
      motif: cupMotif,
      ink: Color(0xFF8A5A3A),
      stickers: [(cupMotif, Color(0xFF8A5A3A)), (beanMotif, Color(0xFF5A3520))],
    ),
    WashiPack._(
      id: 'botanical',
      label: 'Botanical',
      group: PackGroup.anyDay,
      paper: Color(0xFFDDE5BF),
      tapes: [
        PackTape(Color(0xFFF4F3E4), leafMotif, Color(0xFF5C8A55)),
        PackTape(Color(0xFF7FA06B), fernMotif, Color(0xFFEDF3DC)),
        PackTape(Color(0xFFFBE3E2), flowerMotif, Color(0xFFE08A93)),
        PackTape(Color(0xFFC9D8A8), ginghamMotif, Color(0xB8FFFFFF)),
      ],
      motif: leafMotif,
      ink: Color(0xFF5C8A55),
      stickers: [(leafMotif, Color(0xFF5C8A55)), (flowerMotif, Color(0xFFE08A93))],
    ),
    WashiPack._(
      id: 'night-sky',
      label: 'Night sky',
      group: PackGroup.anyDay,
      paper: Color(0xFFD5D9F2),
      tapes: [
        PackTape(Color(0xFF2C3566), starMotif, Color(0xFFF1CD6B)),
        PackTape(Color(0xFF6D78B8), moonMotif, Color(0xFFFFF3CF)),
        PackTape(Color(0xFF1E2549), dotsMotif, Color(0xFFC9D2FF)),
        PackTape(Color(0xFFE9BC58), starMotif, Color(0xFFFFF7DD)),
      ],
      motif: starMotif,
      ink: Color(0xFFE0A02C),
      stickers: [(starMotif, Color(0xFFE0A02C)), (moonMotif, Color(0xFF6D78B8))],
    ),
    WashiPack._(
      id: 'sakura',
      label: 'Sakura',
      group: PackGroup.anyDay,
      paper: Color(0xFFFBE1E8),
      tapes: [
        PackTape(Color(0xFFFBD3DE), sakuraMotif, Color(0xFFE98AA3)),
        PackTape(Color(0xFFE98AA3), petalMotif, Color(0xFFFFEAF0)),
        PackTape(Color(0xFFFFF9EC), sakuraMotif, Color(0xFFEFA3B7)),
        PackTape(Color(0xFFB9D3A8), cherryMotif, Color(0xFFD9486B)),
      ],
      motif: sakuraMotif,
      ink: Color(0xFFE98AA3),
      stickers: [(sakuraMotif, Color(0xFFE98AA3)), (cherryMotif, Color(0xFFD9486B))],
    ),
    WashiPack._(
      id: 'travel',
      label: 'Travel',
      group: PackGroup.anyDay,
      paper: Color(0xFFCFE6EA),
      tapes: [
        PackTape(Color(0xFFFFFBF0), airmailMotif, Color(0xFF4F7FA8)),
        PackTape(Color(0xFF8FC3D0), planeMotif, Color(0xFFFFFFFF)),
        PackTape(Color(0xFFF3DDB3), pinMotif, Color(0xFFCF5B49)),
        PackTape(Color(0xFF4F7FA8), linesMotif, Color(0xFFDDEBF5)),
      ],
      motif: planeMotif,
      ink: Color(0xFF4F7FA8),
      stickers: [(planeMotif, Color(0xFF4F7FA8)), (pinMotif, Color(0xFFCF5B49))],
    ),
    WashiPack._(
      id: 'ramadan',
      label: 'Ramadan',
      group: PackGroup.holidays,
      paper: Color(0xFFCFE3DC),
      tapes: [
        PackTape(Color(0xFF1F5A55), lanternMotif, Color(0xFFF0C565)),
        PackTape(Color(0xFFFFF9EC), crescentMotif, Color(0xFF2E7A70)),
        PackTape(Color(0xFFE9BC58), starMotif, Color(0xFFFFF9EC)),
        PackTape(Color(0xFF7DB5A8), dotsMotif, Color(0xB8FFFFFF)),
      ],
      motif: lanternMotif,
      ink: Color(0xFFD79A2B),
      stickers: [(lanternMotif, Color(0xFFD79A2B)), (crescentMotif, Color(0xFF2E7A70))],
    ),
    WashiPack._(
      id: 'eid',
      label: 'Eid',
      group: PackGroup.holidays,
      paper: Color(0xFFE3EBC6),
      tapes: [
        PackTape(Color(0xFF3F7D5B), ketupatMotif, Color(0xFFA9CB6B)),
        PackTape(Color(0xFFFFF9EC), ketupatMotif, Color(0xFF5E9A4E)),
        PackTape(Color(0xFFE9BC58), crescentMotif, Color(0xFFFFF9EC)),
        PackTape(Color(0xFFA9C98B), ginghamMotif, Color(0xB8FFFFFF)),
      ],
      motif: crescentMotif,
      ink: Color(0xFFD79A2B),
      stickers: [(ketupatMotif, Color(0xFF5E9A4E)), (crescentMotif, Color(0xFFD79A2B))],
    ),
    WashiPack._(
      id: 'christmas',
      label: 'Christmas',
      group: PackGroup.holidays,
      paper: Color(0xFFF6DAD3),
      tapes: [
        PackTape(Color(0xFFC8413A), snowflakeMotif, Color(0xFFFBE6E0)),
        PackTape(Color(0xFFFFF9EC), hollyMotif, Color(0xFF3F7D5B)),
        PackTape(Color(0xFF3F7D5B), treeMotif, Color(0xFFE8F0D8)),
        PackTape(Color(0xFFFFF9EC), candyMotif, Color(0xFFC8413A)),
      ],
      motif: treeMotif,
      ink: Color(0xFF3F7D5B),
      stickers: [(treeMotif, Color(0xFF3F7D5B)), (candyMotif, Color(0xFFC8413A))],
    ),
    WashiPack._(
      id: 'lunar-new-year',
      label: 'Lunar New Year',
      group: PackGroup.holidays,
      paper: Color(0xFFFBD9CE),
      tapes: [
        PackTape(Color(0xFFC5352E), flowerMotif, Color(0xFFF6C9A0)),
        PackTape(Color(0xFFF3C65B), lampionMotif, Color(0xFFC5352E)),
        PackTape(Color(0xFFFFF9EC), lampionMotif, Color(0xFFC5352E)),
        PackTape(Color(0xFFC5352E), megaMendungMotif, Color(0xFFF3C65B)),
      ],
      motif: lampionMotif,
      ink: Color(0xFFC5352E),
      stickers: [(lampionMotif, Color(0xFFC5352E)), (flowerMotif, Color(0xFFE77C86))],
    ),
    WashiPack._(
      id: 'diwali',
      label: 'Diwali',
      group: PackGroup.holidays,
      paper: Color(0xFFF2D9EE),
      tapes: [
        PackTape(Color(0xFF6B2F7E), diyaMotif, Color(0xFFE88A3A)),
        PackTape(Color(0xFFF3A73A), mandalaMotif, Color(0xFFA32E6B)),
        PackTape(Color(0xFFC43F7E), dotsMotif, Color(0xFFFBD98A)),
        PackTape(Color(0xFFFBE9CF), diyaMotif, Color(0xFFA32E6B)),
      ],
      motif: diyaMotif,
      ink: Color(0xFFA3462E),
      stickers: [(diyaMotif, Color(0xFFA3462E)), (mandalaMotif, Color(0xFFC43F7E))],
    ),
    WashiPack._(
      id: 'easter',
      label: 'Easter',
      group: PackGroup.holidays,
      paper: Color(0xFFE6F0D4),
      tapes: [
        PackTape(Color(0xFFFBE08C), bunnyMotif, Color(0xFFFFFFFF)),
        PackTape(Color(0xFFCFE6EA), eggMotif, Color(0xFFE58FA5)),
        PackTape(Color(0xFFD9CDF5), eggMotif, Color(0xFFF5B63F)),
        PackTape(Color(0xFFBFDCA5), tulipMotif, Color(0xFFE77C86)),
      ],
      motif: eggMotif,
      ink: Color(0xFFE58FA5),
      stickers: [(eggMotif, Color(0xFFE58FA5)), (bunnyMotif, Color(0xFFD8C3AE))],
    ),
    WashiPack._(
      id: 'batik',
      label: 'Batik',
      group: PackGroup.culture,
      paper: Color(0xFFEAD6B8),
      tapes: [
        PackTape(Color(0xFF5B321C), kawungMotif, Color(0xFFE3B778)),
        PackTape(Color(0xFFF0DDB9), parangMotif, Color(0xFF8A4E28)),
        PackTape(Color(0xFF27406B), megaMendungMotif, Color(0xFFCFE0F2)),
        PackTape(Color(0xFFB0703A), kawungMotif, Color(0xFFF6E6C6)),
      ],
      motif: kawungMotif,
      ink: Color(0xFFA8622F),
      stickers: [(kawungMotif, Color(0xFFA8622F)), (megaMendungMotif, Color(0xFF27406B))],
    ),
    WashiPack._(
      id: 'egypt',
      label: 'Egypt',
      group: PackGroup.culture,
      paper: Color(0xFFF3E2BC),
      tapes: [
        PackTape(Color(0xFF1F6F78), lotusMotif, Color(0xFFF0C565)),
        PackTape(Color(0xFFE9BC58), pyramidMotif, Color(0xFFA8622F)),
        PackTape(Color(0xFFFFF9EC), papyrusMotif, Color(0xFF1F6F78)),
        PackTape(Color(0xFFC8653A), linesMotif, Color(0xFFF3E2BC)),
      ],
      motif: pyramidMotif,
      ink: Color(0xFFC98B3A),
      stickers: [(pyramidMotif, Color(0xFFC98B3A)), (lotusMotif, Color(0xFF1F6F78))],
    ),
    WashiPack._(
      id: 'maya',
      label: 'Maya',
      group: PackGroup.culture,
      paper: Color(0xFFD9E6CF),
      tapes: [
        PackTape(Color(0xFF2F7D6B), spiralMotif, Color(0xFFF0C565)),
        PackTape(Color(0xFFFFF9EC), stepPyramidMotif, Color(0xFFB4552F)),
        PackTape(Color(0xFFC8653A), maizeMotif, Color(0xFF3F7D5B)),
        PackTape(Color(0xFFE9BC58), spiralMotif, Color(0xFF8C3B2A)),
      ],
      motif: stepPyramidMotif,
      ink: Color(0xFFB4552F),
      stickers: [(stepPyramidMotif, Color(0xFFB4552F)), (maizeMotif, Color(0xFF3F7D5B))],
    ),
    WashiPack._(
      id: 'japan',
      label: 'Japan',
      group: PackGroup.culture,
      paper: Color(0xFFD8E3EE),
      tapes: [
        PackTape(Color(0xFF27406B), seigaihaMotif, Color(0xFFE6EEF6)),
        PackTape(Color(0xFFFFF9EC), fanMotif, Color(0xFFC8413A)),
        PackTape(Color(0xFFA9C0D6), asanohaMotif, Color(0xFFFFFFFF)),
        PackTape(Color(0xFFC8413A), seigaihaMotif, Color(0xFFFBE6E0)),
      ],
      motif: fanMotif,
      ink: Color(0xFFC8413A),
      stickers: [(fanMotif, Color(0xFFC8413A)), (seigaihaMotif, Color(0xFF27406B))],
    ),
    WashiPack._(
      id: 'greece',
      label: 'Greece',
      group: PackGroup.culture,
      paper: Color(0xFFDCE8F2),
      tapes: [
        PackTape(Color(0xFF2F6DA8), meanderMotif, Color(0xFFFFFFFF)),
        PackTape(Color(0xFFFFF9EC), oliveMotif, Color(0xFF6E8B4A)),
        PackTape(Color(0xFFC8743F), amphoraMotif, Color(0xFF3B2B22)),
        PackTape(Color(0xFFFFF9EC), meanderMotif, Color(0xFF2F6DA8)),
      ],
      motif: amphoraMotif,
      ink: Color(0xFFC8743F),
      stickers: [(amphoraMotif, Color(0xFFC8743F)), (oliveMotif, Color(0xFF6E8B4A))],
    ),
    WashiPack._(
      id: 'morocco',
      label: 'Morocco',
      group: PackGroup.culture,
      paper: Color(0xFFD3E6E1),
      tapes: [
        PackTape(Color(0xFF1F6F8B), zelligeMotif, Color(0xFFF0C565)),
        PackTape(Color(0xFFFFF9EC), archMotif, Color(0xFFC8653A)),
        PackTape(Color(0xFFC8653A), zelligeMotif, Color(0xFFFBE3C8)),
        PackTape(Color(0xFF2F7D6B), zelligeMotif, Color(0xFFE6F0D8)),
      ],
      motif: zelligeMotif,
      ink: Color(0xFF1F6F8B),
      stickers: [(zelligeMotif, Color(0xFF1F6F8B)), (archMotif, Color(0xFFC8653A))],
    ),
    WashiPack._(
      id: 'mexico',
      label: 'Mexico',
      group: PackGroup.culture,
      paper: Color(0xFFFBDDD0),
      tapes: [
        PackTape(Color(0xFFE0527A), papelPicadoMotif, Color(0xFFFFF3D6)),
        PackTape(Color(0xFFF3A73A), marigoldMotif, Color(0xFFC8413A)),
        PackTape(Color(0xFFFFF9EC), cactusMotif, Color(0xFF3F7D5B)),
        PackTape(Color(0xFF1F8A8A), papelPicadoMotif, Color(0xFFFFF3D6)),
      ],
      motif: cactusMotif,
      ink: Color(0xFF3F7D5B),
      stickers: [(cactusMotif, Color(0xFF3F7D5B)), (marigoldMotif, Color(0xFFF08A2C))],
    ),
    WashiPack._(
      id: 'nordic',
      label: 'Nordic',
      group: PackGroup.culture,
      paper: Color(0xFFF0DDDA),
      tapes: [
        PackTape(Color(0xFFB93A35), knitMotif, Color(0xFFFFF9EC)),
        PackTape(Color(0xFFFFF9EC), folkFlowerMotif, Color(0xFF27406B)),
        PackTape(Color(0xFF27406B), knitMotif, Color(0xFFE6EEF6)),
        PackTape(Color(0xFFD9E3EA), snowflakeMotif, Color(0xFF27406B)),
      ],
      motif: folkFlowerMotif,
      ink: Color(0xFFB93A35),
      stickers: [(folkFlowerMotif, Color(0xFFB93A35)), (knitMotif, Color(0xFF27406B))],
    ),
    WashiPack._(
      id: 'india',
      label: 'India',
      group: PackGroup.culture,
      paper: Color(0xFFFBE3C4),
      tapes: [
        PackTape(Color(0xFFA32E4F), paisleyMotif, Color(0xFFF3C65B)),
        PackTape(Color(0xFFFFF9EC), blockPrintMotif, Color(0xFF27607A)),
        PackTape(Color(0xFFE88A3A), blockPrintMotif, Color(0xFFFFF3D6)),
        PackTape(Color(0xFF27607A), paisleyMotif, Color(0xFFFBD98A)),
      ],
      motif: paisleyMotif,
      ink: Color(0xFFA32E4F),
      stickers: [(paisleyMotif, Color(0xFFA32E4F)), (blockPrintMotif, Color(0xFF27607A))],
    ),
    WashiPack._(
      id: 'mothers-day',
      label: 'Mother’s Day',
      group: PackGroup.forSomeone,
      paper: Color(0xFFFBDDE1),
      tapes: [
        PackTape(Color(0xFFF6C2CB), tulipMotif, Color(0xFFD9486B)),
        PackTape(Color(0xFFFFF9EC), heartMotif, Color(0xFFE3788C)),
        PackTape(Color(0xFFE3788C), flowerMotif, Color(0xFFFFF9EC)),
        PackTape(Color(0xFFF9E3C8), tulipMotif, Color(0xFFE3788C)),
      ],
      motif: tulipMotif,
      ink: Color(0xFFD9486B),
      stickers: [(tulipMotif, Color(0xFFD9486B)), (heartMotif, Color(0xFFE3788C))],
    ),
    WashiPack._(
      id: 'valentine',
      label: 'Valentine',
      group: PackGroup.forSomeone,
      paper: Color(0xFFFFD3CF),
      tapes: [
        PackTape(Color(0xFFD9486B), heartMotif, Color(0xFFFFE1E6)),
        PackTape(Color(0xFFFFF9EC), heartMotif, Color(0xFFD9486B)),
        PackTape(Color(0xFFF6A9B5), letterMotif, Color(0xFFFFF9EC)),
        PackTape(Color(0xFFA83250), dotsMotif, Color(0xFFFFD3CF)),
      ],
      motif: heartMotif,
      ink: Color(0xFFD9486B),
      stickers: [(heartMotif, Color(0xFFD9486B)), (letterMotif, Color(0xFFE9A0A8))],
    ),
    WashiPack._(
      id: 'birthday',
      label: 'Birthday',
      group: PackGroup.forSomeone,
      paper: Color(0xFFE0D8FF),
      tapes: [
        PackTape(Color(0xFF8E7BD8), balloonMotif, Color(0xFFFFD36B)),
        PackTape(Color(0xFFFFF9EC), cakeMotif, Color(0xFFF28BA0)),
        PackTape(Color(0xFF6FAFB8), confettiMotif, Color(0xFFFFD36B)),
        PackTape(Color(0xFFFFD36B), balloonMotif, Color(0xFFE5766F)),
      ],
      motif: cakeMotif,
      ink: Color(0xFFF28BA0),
      stickers: [(cakeMotif, Color(0xFFF28BA0)), (balloonMotif, Color(0xFF8E7BD8))],
    ),
    WashiPack._(
      id: 'new-year',
      label: 'New Year',
      group: PackGroup.throughTheYear,
      paper: Color(0xFFD9DDF0),
      tapes: [
        PackTape(Color(0xFF1E2549), burstMotif, Color(0xFFF1CD6B)),
        PackTape(Color(0xFFE9BC58), confettiMotif, Color(0xFF1E2549)),
        PackTape(Color(0xFF5B66A6), burstMotif, Color(0xFFFFFFFF)),
        PackTape(Color(0xFFFFF9EC), starMotif, Color(0xFFE0A02C)),
      ],
      motif: burstMotif,
      ink: Color(0xFFD79A2B),
      stickers: [(burstMotif, Color(0xFFD79A2B)), (starMotif, Color(0xFF5B66A6))],
    ),
    WashiPack._(
      id: 'halloween',
      label: 'Halloween',
      group: PackGroup.throughTheYear,
      paper: Color(0xFFE9D3EA),
      tapes: [
        PackTape(Color(0xFF4A2B52), ghostMotif, Color(0xFFFFFFFF)),
        PackTape(Color(0xFFF08A2C), pumpkinMotif, Color(0xFFFFD9A0)),
        PackTape(Color(0xFFFFF9EC), pumpkinMotif, Color(0xFFF08A2C)),
        PackTape(Color(0xFF7B5A94), moonMotif, Color(0xFFFFE9A8)),
      ],
      motif: pumpkinMotif,
      ink: Color(0xFFF08A2C),
      stickers: [(pumpkinMotif, Color(0xFFF08A2C)), (ghostMotif, Color(0xFFC9B6DB))],
    ),
    WashiPack._(
      id: 'kartini',
      label: 'Kartini',
      group: PackGroup.throughTheYear,
      paper: Color(0xFFF5DBD3),
      tapes: [
        PackTape(Color(0xFF8C3B4A), melatiMotif, Color(0xFFFFF9EC)),
        PackTape(Color(0xFFFFF9EC), letterMotif, Color(0xFFC98B7E)),
        PackTape(Color(0xFFD9A0A0), melatiMotif, Color(0xFFFFF9EC)),
        PackTape(Color(0xFF5B321C), parangMotif, Color(0xFFD9A46C)),
      ],
      motif: letterMotif,
      ink: Color(0xFFC98B7E),
      stickers: [(letterMotif, Color(0xFFC98B7E)), (melatiMotif, Color(0xFFE6A6B0))],
    ),
    WashiPack._(
      id: '17-august',
      label: '17 August',
      group: PackGroup.throughTheYear,
      paper: Color(0xFFFBE3DE),
      tapes: [
        PackTape(Color(0xFFFFF9EC), pennantsMotif, Color(0xFF9C5148)),
        PackTape(Color(0xFFD13B34), starMotif, Color(0xFFFFFFFF)),
        PackTape(Color(0xFFD13B34), kerupukMotif, Color(0xFFFFF3DD)),
        PackTape(Color(0xFFFFF9EC), linesMotif, Color(0xFFD13B34)),
      ],
      motif: pennantsMotif,
      ink: Color(0xFF9C5148),
      stickers: [(pennantsMotif, Color(0xFF9C5148)), (kerupukMotif, Color(0xFFF3DDB0))],
    ),
  ];

  @override
  bool operator ==(Object other) => other is WashiPack && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The pack that everything within is dressed in: a creation's own, or the app's.
class PackScope extends InheritedWidget {
  const PackScope({required this.pack, required super.child, this.paper = false, super.key});

  final WashiPack pack;

  /// Its paper lies under it too, not only the tapes are its own.
  final bool paper;

  static WashiPack of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PackScope>()?.pack ?? WashiPack.everyday;

  /// The pack whose paper lies here; null on the app's own.
  static WashiPack? paperAt(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PackScope>();
    return scope != null && scope.paper && !scope.pack.isEveryday ? scope.pack : null;
  }

  @override
  bool updateShouldNotify(PackScope old) => old.pack != pack || old.paper != paper;
}

/// A creation's place, in its own [pack]: pages, cards and tapes within follow. In the dark
/// the paper only tints it.
class Dressed extends StatelessWidget {
  const Dressed({required this.pack, required this.child, super.key});

  final WashiPack pack;
  final Widget child;

  static Color groundOf(BuildContext context, WashiPack pack) {
    final theme = Theme.of(context);
    return theme.brightness == Brightness.dark
        ? Color.alphaBlend(pack.paper.withValues(alpha: 0.12), theme.colorScheme.surface)
        : pack.paper;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ground = groundOf(context, pack);
    return Theme(
      data: pack.isEveryday
          ? theme
          : theme.copyWith(
              scaffoldBackgroundColor: ground,
              appBarTheme: theme.appBarTheme.copyWith(backgroundColor: ground),
              colorScheme: theme.colorScheme.copyWith(surface: ground),
            ),
      child: PackScope(pack: pack, paper: true, child: child),
    );
  }
}

/// The motif of the pack whose paper lies here, large and hardly there, behind [child].
/// Nothing on the app's own paper.
class PackGround extends StatelessWidget {
  const PackGround({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pack = PackScope.paperAt(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        if (pack != null)
          Positioned.fill(
            child: RepaintBoundary(
              child: ClipRect(child: CustomPaint(painter: FaintMotif(pack))),
            ),
          ),
        child,
      ],
    );
  }
}

/// A pack's motif all over its paper.
class FaintMotif extends CustomPainter {
  const FaintMotif(this.pack, {this.step = 68, this.strength = 0.11});

  final WashiPack pack;

  /// From one to the next.
  final double step;
  final double strength;

  static const _turn = -0.21;

  @override
  void paint(Canvas canvas, Size size) {
    final paper = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(paper)
      ..saveLayer(paper, Paint()..color = Color.fromRGBO(0, 0, 0, strength))
      ..rotate(_turn);
    final scale = step * 0.5 / Motif.size;
    // The turned page reaches this far up and to the side.
    final left = -size.height * 0.21;
    final bottom = size.height + size.width * 0.21;
    var row = 0;
    for (var y = 0.0; y < bottom; y += step * 0.8, row++) {
      for (var x = left - (row.isEven ? 0 : step / 2); x < size.width; x += step) {
        canvas
          ..save()
          ..translate(x, y)
          ..scale(scale);
        pack.motif.paint(canvas, pack.ink);
        canvas.restore();
      }
    }
    canvas
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(FaintMotif old) =>
      old.pack != pack || old.step != step || old.strength != strength;
}

/// The outline of a strip of washi: straight along its sides, torn at the ends.
Path tornStrip(Size size) {
  final Size(width: w, height: h) = size;
  const teeth = 4;
  const bite = 3.0;
  final strip = Path()
    ..moveTo(bite, 0)
    ..lineTo(w - bite, 0);
  for (var i = 1; i <= teeth * 2; i++) {
    strip.lineTo(i.isOdd ? w : w - bite, h * i / (teeth * 2));
  }
  strip.lineTo(bite, h);
  for (var i = teeth * 2 - 1; i >= 0; i--) {
    strip.lineTo(i.isOdd ? 0 : bite, h * i / (teeth * 2));
  }
  return strip..close();
}

/// A strip of a pack's washi, its motif all along it.
class PackTapePainter extends CustomPainter {
  const PackTapePainter(this.tape);

  final PackTape tape;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipPath(tornStrip(size))
      ..drawRect(Offset.zero & size, Paint()..color = tape.color.withValues(alpha: 0.94));
    // One row, as large as the strip is high; two on something much higher than a tape.
    final rows = size.height > 40 ? 2 : 1;
    final box = size.height / rows * 0.86;
    final top = (size.height - box * rows) / 2;
    for (var row = 0; row < rows; row++) {
      for (var x = 0.0; x < size.width; x += box) {
        canvas
          ..save()
          ..translate(x, top + row * box)
          ..scale(box / Motif.size)
          // Lines that run on into the next box stop at its edge.
          ..clipRect(const Rect.fromLTWH(0, -4, Motif.size, Motif.size + 8));
        tape.motif.paint(canvas, tape.ink);
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PackTapePainter old) => old.tape != tape;
}

/// A strip of [tape] whichever pack is in use here.
class PackStrip extends StatelessWidget {
  const PackStrip(this.tape, {this.width = 84, this.height = 20, super.key});

  final PackTape tape;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size(width, height), painter: PackTapePainter(tape)),
  );
}
