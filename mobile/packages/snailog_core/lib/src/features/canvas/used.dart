import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Ink;

import '../../i18n/tr.dart';
import 'fonts.dart';
import 'page_painter.dart' show paintPaper;
import 'paint.dart';
import 'plan_page.dart' show isGathered, isPlanned;
import 'recall.dart' show RecallLook;
import 'rolls.dart';
import 'shelf.dart';
import 'things.dart';

/// What a page is made with, by kind.
enum UsedKind {
  washi,
  sticker,
  stamp,
  photo,
  shape,
  pen,
  font,
  paper;

  String get label => switch (this) {
    washi => tr('Washi'),
    sticker => tr('Stickers'),
    stamp => tr('Stamps'),
    photo => tr('Photos'),
    shape => tr('Shapes'),
    pen => tr('Pens'),
    font => tr('Fonts'),
    paper => tr('Paper'),
  };
}

/// One washi, sticker, pen... and how much of it was used.
class Used {
  const Used(this.kind, this.id, this.look, {this.amount, this.pages = 1});

  final UsedKind kind;
  final String id;

  /// One of the things that were made with it, or the paper: it's drawn like that.
  final Object look;

  /// Millimetres of washi, else how many. Null for what's only used, like a pen.
  final double? amount;

  /// How many pages it's on.
  final int pages;

  /// For others: the name of it and how much, never what it says or looks like.
  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'id': id,
    if (amount case final amount?) 'amount': (amount * 10).round() / 10,
  };
}

/// What [thing] is made with. The lines of a skeleton or a layout are part of the paper.
Iterable<Used> usesOf(Thing thing) sync* {
  switch (thing) {
    case Tape():
      yield Used(UsedKind.washi, thing.roll, thing, amount: thing.length);
    case Sticker() when !isPlanned(thing.id):
      yield Used(
        UsedKind.sticker,
        // A reminder is the same one on another day.
        RecallLook.of(thing.picture) == null ? thing.picture : thing.picture.split(':').first,
        thing,
        amount: 1,
      );
    case Photo():
      yield Used(UsedKind.photo, '', thing, amount: 1);
    case Frame() when !thing.printed:
      yield Used(UsedKind.shape, thing.drawn == null ? thing.form.name : 'drawn', thing, amount: 1);
    case Words() when !thing.printed && thing.text.trim().isNotEmpty:
      yield Used(UsedKind.font, thing.style.font, thing);
    case Ink() when !thing.printed:
      for (final stroke in thing.strokes) {
        if (stroke.nib == Nib.rule) continue;
        final line = Ink(id: '', strokes: [stroke], pose: const Pose(Offset.zero), size: Size.zero);
        yield stroke.nib == Nib.stamp
            // One with a date is the same one the next day.
            ? Used(
                UsedKind.stamp,
                (stroke.print ?? allStickers.first).split(':').first,
                line,
                amount: 1,
              )
            : Used(UsedKind.pen, stroke.nib.name, line);
      }
    default:
  }
}

/// All that [leaf] is made with: by kind, the most used first.
List<Used> usedOn(Leaf leaf) {
  final paper = leaf.paper;
  final color = paper.color.toARGB32().toRadixString(16);
  // What was cut out of a photo is that photo still, not one more.
  final seen = {
    for (final thing in leaf.things)
      if (thing is Photo && thing.piece == null) thing.picture,
  };
  bool more(Thing thing) => thing is! Photo || thing.piece == null || seen.add(thing.picture);
  return _together([
    for (final thing in leaf.things)
      if (more(thing)) ...usesOf(thing),
    Used(UsedKind.paper, paper.photo ?? '$color/${paper.ruling.name}', paper),
  ], samePage: true);
}

/// The same of several pages, or of all.
List<Used> usedOnAll(Iterable<List<Used>> pages) => _together(pages.expand((one) => one));

List<Used> _together(Iterable<Used> all, {bool samePage = false}) {
  final found = <(UsedKind, String), Used>{};
  for (final one in all) {
    final before = found[(one.kind, one.id)];
    found[(one.kind, one.id)] = before == null
        ? one
        : Used(
            one.kind,
            one.id,
            before.look,
            amount: one.amount == null ? null : before.amount! + one.amount!,
            pages: samePage ? 1 : before.pages + one.pages,
          );
  }
  final order = [...found.values.indexed]
    ..sort((a, b) {
      final kind = a.$2.kind.index.compareTo(b.$2.kind.index);
      if (kind != 0) return kind;
      final more = (b.$2.amount ?? b.$2.pages).compareTo(a.$2.amount ?? a.$2.pages);
      return more != 0 ? more : a.$1.compareTo(b.$1);
    });
  return [for (final (_, one) in order) one];
}

/// How often each colour was taken for a line, a shape or words on [leaf].
Map<int, int> coloursOn(Leaf leaf) {
  final found = <int, int>{};
  void add(Color color) => found[color.toARGB32()] = (found[color.toARGB32()] ?? 0) + 1;
  for (final thing in leaf.things) {
    if (thing.printed) continue;
    switch (thing) {
      case Ink(:final strokes):
        strokes.where((one) => one.nib != Nib.rule).map((one) => one.color).forEach(add);
      case Words(:final style):
        add(style.color);
      case Frame(:final line, :final filled):
        [?line, ?filled].forEach(add);
      default:
    }
  }
  return found;
}

// ---- in words

String nibLabel(Nib nib) => switch (nib) {
  Nib.pencil => tr('Pencil'),
  Nib.pen => tr('Pen'),
  Nib.fountain => tr('Fountain'),
  Nib.brush => tr('Brush'),
  Nib.paint => tr('Paint'),
  Nib.marker => tr('Marker'),
  Nib.crayon => tr('Crayon'),
  Nib.sponge => tr('Sponge'),
  Nib.stamp => tr('Ink stamp'),
  Nib.dashes => tr('Dashes'),
  Nib.neon => 'Neon',
  Nib.soft => tr('Blurry'),
  Nib.glossy => tr('3D'),
  Nib.rule => tr('Lines'),
};

String formLabel(FrameForm form) => switch (form) {
  FrameForm.box => tr('Box'),
  FrameForm.circle => tr('Circle'),
  FrameForm.heart => tr('Heart'),
  FrameForm.star => tr('Star'),
  FrameForm.cloud => tr('Cloud'),
  FrameForm.banner => tr('Banner'),
  FrameForm.tag => tr('Tag'),
  FrameForm.bubble => tr('Bubble'),
  FrameForm.arrow => tr('Arrow'),
  FrameForm.flower => tr('Flower'),
  FrameForm.ticket => tr('Ticket'),
  FrameForm.stamp => tr('Stamp'),
  FrameForm.burst => tr('Burst'),
  FrameForm.moon => tr('Moon'),
  FrameForm.drop => tr('Drop'),
  FrameForm.leaf => tr('Leaf'),
  FrameForm.triangle => tr('Triangle'),
  FrameForm.diamond => tr('Diamond'),
  FrameForm.hexagon => tr('Hexagon'),
};

String rulingLabel(Ruling ruling) => switch (ruling) {
  Ruling.none => tr('Plain'),
  Ruling.dots => tr('Dots'),
  Ruling.lines => tr('Lines'),
  Ruling.grid => tr('Grid'),
};

/// What the one called [id] is called: the pack it's from, the kind of pen; what someone made
/// has the first of its hashtags in [tags], if it has any.
String usedName(UsedKind kind, String id, {Map<String, Set<String>> tags = const {}}) {
  String own([String before = '']) => switch (tags['$before$id']?.firstOrNull) {
    final tag? => '#$tag',
    null => tr('Handmade'),
  };
  return switch (kind) {
    UsedKind.washi => allRolls.where((one) => one.id == id).firstOrNull?.name ?? own(),
    UsedKind.sticker => RecallLook.of(id)?.$1.label ?? _packOf(id) ?? own(),
    UsedKind.stamp => id == 'bar' || id == 'round' ? tr('Date') : _packOf(id) ?? own('stamp:'),
    UsedKind.photo => tr('Photo'),
    UsedKind.shape => switch (FrameForm.values.asNameMap()[id]) {
      final form? => formLabel(form),
      null => tr('Handmade'),
    },
    UsedKind.pen => switch (Nib.values.asNameMap()[id]) {
      final nib? => nibLabel(nib),
      null => id,
    },
    UsedKind.font => fontLabel(id),
    UsedKind.paper => switch (Ruling.values.asNameMap()[id.split('/').last]) {
      final ruling? => rulingLabel(ruling),
      null => own(),
    },
  };
}

String? _packOf(String sticker) => motifStickers.containsKey(sticker)
    ? stickersByPack.where((pack) => pack.$2.contains(sticker)).firstOrNull?.$1
    : null;

/// "12.4 cm", "3.27 m"; with a comma where that's how it's written.
String lengthText(double millimetres) {
  final text = millimetres < 1000
      ? '${(millimetres / 10).toStringAsFixed(1)} cm'
      : '${(millimetres / 1000).toStringAsFixed(2)} m';
  return const {
        AppLanguage.english,
        AppLanguage.malay,
        AppLanguage.japanese,
        AppLanguage.korean,
        AppLanguage.chinese,
        AppLanguage.thai,
      }.contains(appLanguage)
      ? text
      : text.replaceFirst('.', ',');
}

/// "12.4 cm", "2×"; nothing for what's only used.
String amountText(UsedKind kind, double? amount) => switch (kind) {
  _ when amount == null => '',
  UsedKind.washi => lengthText(amount),
  _ => '${amount.round()}×',
};

// ---- in pictures

/// How everything in a list looks, in one picture: squares, side by side in rows. Others get
/// that as well, so they needn't have the stickers and washi someone made.
abstract final class Swatches {
  static const across = 8;
  static const side = 128.0;

  /// In one picture, and for others to see.
  static const most = 120;

  static Size sizeFor(int count) => Size(across * side, (count / across).ceil() * side);

  static Set<String> picturesOf(Iterable<Used> all) => {
    for (final one in all)
      ...switch (one.look) {
        Paper(:final picture) => [?picture],
        Sticker(:final picture) || Photo(:final picture) => [picture],
        Tape(:final roll) => washiOf(roll)?.pictures ?? const <String>[],
        Ink(:final strokes) => [for (final stroke in strokes) ?stroke.ownPrint],
        _ => const <String>[],
      },
  };

  static void paint(Canvas canvas, List<Used> all, Pictures pictures) {
    for (final (index, one) in all.indexed) {
      canvas
        ..save()
        ..translate(index % across * side, index ~/ across * side)
        ..clipRect(const Rect.fromLTWH(0, 0, side, side))
        ..scale(side / _cell);
      _paintOne(canvas, one, pictures);
      canvas.restore();
    }
  }

  /// A square, in millimetres.
  static const _cell = 40.0;

  static void _paintOne(Canvas canvas, Used one, Pictures pictures) {
    const middle = Offset(_cell / 2, _cell / 2);
    Pose fit(Size size) => Pose(middle, scale: 34 / size.longestSide);
    switch (one.look) {
      case final Paper paper:
        const sheet = Size(74, 105);
        canvas
          ..translate(7.5, 2)
          ..scale(25 / sheet.width);
        paintPaper(canvas, sheet, paper, pictures);
      case final Tape tape:
        final across = Offset(17, tape.width > 24 ? 0 : -3);
        final wide = math.min(tape.width, 30.0);
        // Between those put there by hand there can be much room: the first is what's seen.
        final before = switch (washiOf(tape.roll)) {
          OwnWashi(byHand: true, :final spots) => math.max(
            17.0,
            spots.map((spot) => spot.at.dx).reduce(math.min) * wide,
          ),
          _ => 17.0,
        };
        paintThing(
          canvas,
          Tape(
            id: '',
            roll: tape.roll,
            width: wide,
            seed: tape.seed,
            line: [middle - across * (before / 17), middle + across],
            ends: tape.ends,
          ),
          pictures,
        );
      case final Sticker sticker:
        paintThing(
          canvas,
          Sticker(id: '', picture: sticker.picture, pose: fit(sticker.size), size: sticker.size),
          pictures,
        );
      case final Photo photo:
        paintThing(canvas, photo.posed(fit(photo.size)), pictures);
      case final Frame frame:
        paintThing(
          canvas,
          Frame(
            id: '',
            pose: fit(frame.size),
            size: frame.size,
            form: frame.form,
            line: frame.line ?? (frame.filled == null ? const Color(0xFF6B5443) : null),
            filled: frame.filled,
            blend: frame.blend,
            drawn: frame.drawn,
            corner: frame.corner,
            square: frame.square,
            wide: math.min(frame.wide, 3),
          ),
          pictures,
        );
      case Ink(strokes: [final stroke, ...]):
        final size = stroke.nib == Nib.stamp ? const Size(60, 60) : const Size(60, 44);
        canvas
          ..translate(2, (_cell - size.height * 0.6) / 2)
          ..scale(0.6);
        paintNib(canvas, size, stroke.nib, stroke.color, print: stroke.print, pictures: pictures);
      case Words(:final style):
        final words = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: 'Aa',
            style: fontStyle(
              style.font,
              bold: style.bold,
            ).copyWith(fontSize: 21, color: const Color(0xFF2B211B)),
          ),
        )..layout();
        words
          ..paint(canvas, middle - words.size.center(Offset.zero))
          ..dispose();
      default:
    }
  }
}

/// A wave drawn with [nib], or one print of a stamp, in the middle of [size].
void paintNib(Canvas canvas, Size size, Nib nib, Color color, {String? print, Pictures? pictures}) {
  // Wide ones are drawn smaller, or the wave in them can't be seen.
  final scale = switch (nib) {
    Nib.paint => 1.1,
    Nib.sponge => 1.2,
    Nib.stamp => size.height / Nib.stamp.size,
    Nib.marker || Nib.soft => 2.0,
    _ => 3.0,
  };
  canvas.scale(scale);
  final (w, h) = (size.width / scale, size.height / scale);
  paintStroke(
    canvas,
    pictures: pictures,
    Stroke(
      nib: nib,
      color: color,
      // The tips of a brush are long.
      size: nib == Nib.brush ? 0.55 : 1,
      print: print,
      points: [
        if (nib == Nib.stamp)
          Offset(w / 2, h / 2)
        else
          for (var i = 0; i <= 24; i++)
            Offset(w * (0.1 + 0.8 * i / 24), h * (0.5 - 0.2 * math.sin(i / 24 * math.pi * 2))),
      ],
    ),
  );
}

// ---- over the pages

/// What's on a page, counted.
class PageUse {
  PageUse(Leaf leaf)
    : isEmpty = leaf.isEmpty,
      gathers =
          leaf.things.any((one) => isGathered(one.id)) &&
          leaf.things.every((one) => isPlanned(one.id)),
      used = usedOn(leaf),
      colours = coloursOn(leaf);

  final bool isEmpty;

  /// Something of other planners is on it, and nothing was stuck on it by hand.
  final bool gathers;
  final List<Used> used;
  final Map<int, int> colours;
}

/// When something called [id] was made: that's what an id begins with.
DateTime? madeAt(String id) {
  // One of a planner is of the day it's for.
  if (planIn(id) case (_, final day)?) return day;
  if (!RegExp(r'^[0-9a-z]{11,14}$').hasMatch(id)) return null;
  final at = DateTime.fromMicrosecondsSinceEpoch(int.parse(id.substring(0, 10), radix: 36));
  return at.year > 2024 && at.year < 2085 ? at : null;
}

/// What the journals add up to.
class JournalSum {
  const JournalSum({
    required this.pages,
    required this.used,
    required this.colours,
    required this.months,
    this.begun = const [],
  });

  /// Those with something on them.
  final int pages;

  /// Those pages, and the day each is of; the newest first.
  final List<({String page, BookSize size, DateTime at})> begun;
  final List<Used> used;

  /// The most used first.
  final List<Color> colours;

  /// Pages begun in each month, from the first to the last one with any.
  final List<({int year, int month, int pages})> months;

  double get washi => used
      .where((one) => one.kind == UsedKind.washi)
      .fold(0, (sum, one) => sum + (one.amount ?? 0));
}

extension Counting on Shelf {
  /// What [page] is made with, as it was last written.
  Future<PageUse> useOf(String page) async {
    await written;
    final stamp = changedAt(page);
    if (uses[page] case (final at, final use) when at == stamp) return use;
    final use = PageUse(await read(page));
    uses[page] = (stamp, use);
    return use;
  }

  /// All that [book] is made with, its cover too.
  Future<List<Used>> usedInBook(Book book) async {
    final all = <List<Used>>[];
    for (final page in book.pages) {
      final use = await useOf(page);
      if (!use.isEmpty) all.add(use.used);
    }
    all.add(_onCover(await useOf(book.front)));
    return usedOnAll(all);
  }

  /// Under what's stuck on a cover there's no paper.
  static List<Used> _onCover(PageUse use) => [
    for (final one in use.used)
      if (one.kind != UsedKind.paper) one,
  ];

  /// Of all pages begun from [from] until and with [to], or of all there are.
  Future<JournalSum> sum({DateTime? from, DateTime? to}) async {
    bool within(DateTime? at) => from == null && to == null
        ? true
        : at != null &&
              (from == null || !at.isBefore(from)) &&
              (to == null || at.isBefore(DateTime(to.year, to.month, to.day + 1)));
    final all = <List<Used>>[];
    final colours = <int, int>{};
    final months = <(int, int), int>{};
    final begun = <({String page, BookSize size, DateTime at})>[];
    var pages = 0;
    void add(PageUse use, List<Used> used) {
      all.add(used);
      use.colours.forEach((color, times) => colours[color] = (colours[color] ?? 0) + times);
    }

    for (final book in [...books]) {
      for (final page in [...book.pages]) {
        final at = madeAt(page);
        if (!within(at)) continue;
        final use = await useOf(page);
        if (use.isEmpty) continue;
        // What's in another planner is counted there.
        if (use.gathers &&
            at != null &&
            isPlanner(book) &&
            !plans.isPageFilled(book.id, at, own: true)) {
          continue;
        }
        pages++;
        if (at != null) {
          months[(at.year, at.month)] = (months[(at.year, at.month)] ?? 0) + 1;
          begun.add((page: page, size: book.size, at: at));
        }
        add(use, use.used);
      }
      if (within(madeAt(book.id))) {
        final cover = await useOf(book.front);
        add(cover, _onCover(cover));
      }
    }
    int place((int, int) month) => month.$1 * 12 + month.$2 - 1;
    final places = [...months.keys.map(place)];
    final favourites = [...colours.entries]..sort((a, b) => b.value.compareTo(a.value));
    return JournalSum(
      pages: pages,
      used: usedOnAll(all),
      colours: [for (final one in favourites) Color(one.key)],
      begun: begun..sort((a, b) => b.at.compareTo(a.at)),
      months: [
        if (places.isNotEmpty)
          for (var at = places.reduce(math.min); at <= places.reduce(math.max); at++)
            (year: at ~/ 12, month: at % 12 + 1, pages: months[(at ~/ 12, at % 12 + 1)] ?? 0),
      ],
    );
  }
}
