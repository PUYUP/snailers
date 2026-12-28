import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/painting.dart';

import '../../i18n/tr.dart';
import 'fonts.dart';
import 'paint.dart';
import 'recording.dart';
import 'rolls.dart';
import 'shelf.dart';
import 'small_pictures.dart';
import 'skeletons.dart';
import 'things.dart';
import 'thumbs.dart';

/// The hand moves the page, and nothing on it: only what was tapped first can be moved.
enum Tool { hand, washi, stickers, frames, pens, words }

/// What the finger on the page is doing.
enum _Doing {
  nothing,
  waiting,
  sliding,
  pulling,
  drawing,
  erasing,
  framing,
  shaping,
  moving,
  corner,
  end,
  picking,
}

typedef _State = ({List<Thing> things, Paper paper});

/// The open page and what fingers do to it. Fingers come in screen points, things lie in
/// millimetres; [scale] and [origin] are the view between them.
class CanvasEditor extends ChangeNotifier {
  CanvasEditor(this.shelf, {required this.pro, this.cover}) {
    for (final roll in motifStickers.keys) {
      _motifs.add(roll);
    }
  }

  /// Rings when only what's under the finger has changed: enough to paint the page again,
  /// without building all that's around it.
  final ValueNotifier<int> hand = ValueNotifier(0);

  final Shelf shelf;
  bool pro;

  /// The book whose cover this is about, instead of a page.
  final Book? cover;
  String get _open => cover?.front ?? shelf.page;

  /// Called when a roll is used up.
  void Function(String roll)? onRollEmpty;

  /// A tap where words are to be typed.
  void Function(Words words, {required bool fresh})? onWrite;

  // ---- the page

  List<Thing> things = const [];
  Paper paper = const Paper();
  bool ready = false;

  BookSize get book => (cover ?? shelf.current).size;
  int get pageIndex => shelf.current.pages.indexOf(shelf.page);
  int get pageCount => shelf.current.pages.length;

  Future<void> _fetchFonts() async {
    final fonts = {
      for (final thing in things)
        if (thing is Words && !fontIsHere(thing.style.font, bold: thing.style.bold))
          (thing.style.font, thing.style.bold),
    };
    for (final (font, bold) in fonts) {
      if (await fetchFont(font, bold: bold)) {
        drawnAgain++;
        notifyListeners();
      }
    }
  }

  /// Words in [font], once it's here. False if it can't be fetched.
  Future<bool> useFont(String font) async {
    if (!await fetchFont(font)) return false;
    if (chosenThings.any((thing) => thing is Words && thing.style.bold)) {
      await fetchFont(font, bold: true);
    }
    drawnAgain++;
    if (!ownFonts.contains(font)) {
      recentFonts
        ..remove(font)
        ..insert(0, font);
    }
    styleWords((style) => style.copyWith(font: font));
    return true;
  }

  Future<void> useBold(bool bold) async {
    final font = switch (single) {
      final Words words => words.style.font,
      _ => wordStyle.font,
    };
    // Without internet the letters are thickened as they are.
    if (bold && await fetchFont(font, bold: true)) drawnAgain++;
    styleWords((style) => style.copyWith(bold: bold));
  }

  /// What was picked from all there is, the last one first: at hand in the drawer.
  final List<String> recentFonts = [];
  final List<String> recentRolls = [];
  final List<String> recentStickers = [];
  final List<String> recentStamps = [];
  final List<FrameForm> recentForms = [];

  Future<void> load() async {
    _recorder?.close();
    ready = false;
    final page = _open;
    // Held from before it's read, so nothing else is written on it from then on.
    shelf.hold(page);
    if (_page.isNotEmpty) shelf.release(_page);
    _page = page;
    final leaf = await shelf.read(page);
    things = leaf.things;
    paper = leaf.paper;
    _kept = (things: things, paper: paper);
    chosen = {};
    _undo.clear();
    _redo.clear();
    _lastInk = null;
    message = null;
    _forgetPhotos();
    // With all its pictures, or it would be painted again for each that comes.
    final reading = [for (final id in _needed) _reading[id] ??= _readPicture(id)];
    if (reading.isNotEmpty) {
      await Future.any([
        Future.wait(reading),
        Future<void>.delayed(const Duration(milliseconds: 700)),
      ]);
    }
    // To look around first, without anything sticking to the page.
    tool = Tool.hand;
    _lent = false;
    selecting = false;
    boxing = false;
    shaping = false;
    ready = true;
    unawaited(_fetchFonts());
    if (_space != null) fit();
    // What's on a cover isn't recorded.
    if (cover == null) (_recorder ??= Recorder(this)).begin(page, leaf);
    notifyListeners();
  }

  Recorder? _recorder;

  /// How long someone was at this page, and whether that's being counted right now.
  Duration get spent => _recorder?.spent ?? Duration.zero;
  bool get counting => _recorder?.running ?? false;

  /// The page that [things] are of, and what was on it when it was last written.
  String _page = '';
  _State? _kept;

  Timer? _saving;
  void _later() {
    _saving?.cancel();
    _saving = Timer(const Duration(milliseconds: 1500), () {
      // Not under a moving finger.
      busy ? _later() : unawaited(save());
    });
  }

  Future<void> save() async {
    _saving?.cancel();
    _saving = null;
    if (!ready) return;
    // Its own page, also when another one was opened in the meantime.
    final (page, now) = (_page, (things: things, paper: paper));
    if (!identical(_kept?.things, now.things) || !identical(_kept?.paper, now.paper)) {
      _kept = now;
      await shelf.write(page, Leaf(paper: now.paper, things: now.things));
    }
    _recorder?.keep();
    await shelf.save();
  }

  Future<void> open(String bookId, String pageId) async {
    await save();
    shelf
      ..book = bookId
      ..page = pageId;
    await shelf.save();
    await load();
  }

  /// To the next page or the one before; past the last one there's a new one.
  Future<void> turn(int by) async {
    final pages = shelf.current.pages;
    final to = pageIndex + by;
    if (to < 0) return;
    if (to < pages.length) return open(shelf.book, pages[to]);
    await save();
    final [fresh] = await shelf.insert([Leaf(paper: paper)]);
    await open(shelf.book, fresh);
  }

  Color get lines => paper.isDark ? const Color(0xFFE9DDCB) : const Color(0xFF6B5443);

  /// [skeleton] on [count] pages: this one if it's empty, and new ones.
  Future<void> layOut(Skeleton skeleton, {int count = 1}) =>
      _layOut(skeleton.label, () => skeleton.build(book.page, lines), count);

  Future<void> layOutOwn(Layout layout, {int count = 1}) =>
      _layOut(layout.name, () => layout.on(book.page), count);

  /// This page as a layout to use again.
  Future<void> keepLayout(String name) async {
    await shelf.keepLayout(Layout(id: freshId(), name: name, size: book.page, things: things));
    message = tr('Layout “{name}” saved.', {'name': name});
    notifyListeners();
  }

  Future<void> _layOut(String label, List<Thing> Function() build, int count) async {
    final fresh = things.isEmpty ? count - 1 : count;
    final here = things.isEmpty;
    if (here) {
      _remember();
      things = build();
    }
    await save();
    if (fresh > 0) {
      final ids = await shelf.insert([
        for (var i = 0; i < fresh; i++) Leaf(paper: paper, things: build()),
      ]);
      if (!here) await open(shelf.book, ids.first);
    }
    message = things.isEmpty
        ? tr('An empty page, ready to use.')
        : (count == 1
              ? tr('{name} laid out and locked. Fill it in any time.', {'name': label})
              : tr('{name} laid out on {count} pages. The arrows at the top go to the next one.', {
                  'name': label,
                  'count': count,
                }));
    notifyListeners();
  }

  // ---- back and forth

  final List<_State> _undo = [];
  final List<_State> _redo = [];
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void _remember() {
    _undo.add((things: things, paper: paper));
    if (_undo.length > 200) _undo.removeAt(0);
    _redo.clear();
  }

  void undo() => _step(_undo, _redo);
  void redo() => _step(_redo, _undo);

  void _step(List<_State> from, List<_State> to) {
    if (from.isEmpty) return;
    to.add((things: things, paper: paper));
    final state = from.removeLast();
    things = state.things;
    paper = state.paper;
    chosen = {};
    message = null;
    _changed();
  }

  void _changed() {
    chosen = chosen.where((id) => things.any((thing) => thing.id == id)).toSet();
    _later();
    notifyListeners();
  }

  void usePaper(Paper paper) {
    _remember();
    this.paper = paper;
    _changed();
  }

  // ---- pictures of stickers

  final List<String> _motifs = [];
  final Map<String, ui.Image> _pictures = {};
  final Map<String, Future<void>> _reading = {};

  /// The pictures on this page that must come from a file and aren't here yet.
  Set<String> get _needed => {
    ...picturesOn(Leaf(paper: paper, things: things)),
    ?cover?.cover.photo,
    ?cover?.cover.sticker,
  }.where((id) => !id.contains('/') && !_pictures.containsKey(id)).toSet();
  final Map<String, ({ByteData bytes, int width, int height})> _seeThrough = {};

  ui.Image? picture(String id) {
    if (_pictures[id] case final picture?) return picture;
    if (motifPicture(id) case final picture?) {
      _pictures[id] = picture;
      unawaited(_mapOf(id, picture));
      return picture;
    }
    _reading[id] ??= _readPicture(id);
    return null;
  }

  /// The same in small, for lists: there can be hundreds in them.
  ui.Image? small(String id) => _pictures[id] ?? (id.contains('/') ? picture(id) : _small(id));

  late final SmallPictures _small = SmallPictures((id) async {
    final file = shelf.stickerFile(id);
    if (!file.existsSync()) await shelf.onMissing?.call(id);
    return file.existsSync() ? file.readAsBytes() : null;
  })..addListener(_smallCame);

  void _smallCame() {
    drawnAgain++;
    notifyListeners();
  }

  static const _longest = 1400;

  /// Photos of other pages, which would fill the memory of the phone in a while.
  void _forgetPhotos() {
    final here = {for (final thing in things.whereType<Photo>()) thing.picture};
    final gone = [
      for (final id in _reading.keys)
        if (id.startsWith('photo_') && !here.contains(id) && _pictures.containsKey(id)) id,
    ];
    for (final id in gone) {
      unawaited(_reading.remove(id));
      _pictures.remove(id)?.dispose();
    }
  }

  Future<void> _readPicture(String id) async {
    try {
      final File file = shelf.stickerFile(id);
      if (!file.existsSync()) await shelf.onMissing?.call(id);
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes()),
        // As sharp as a page can show, and no more: photos take a lot of memory.
        getTargetSize: (width, height) {
          final scale = _longest / math.max(width, height);
          return scale >= 1
              ? const ui.TargetImageSize()
              : ui.TargetImageSize(width: (width * scale).round());
        },
      );
      final picture = (await codec.getNextFrame()).image;
      _pictures[id] = picture;
      drawnAgain++;
      notifyListeners();
      // Only of stickers it's asked where they're empty.
      if (shelf.stickers.any((one) => one.id == id) ||
          things.any((thing) => thing is Sticker && thing.picture == id)) {
        await _mapOf(id, picture);
      }
    } on Object {
      // Its file is gone or broken: the page works without it.
    }
  }

  /// The same, once it has been read; null when that can't be done.
  Future<ui.Image?> pictureOf(String id) async {
    if (picture(id) case final there?) return there;
    await _reading[id];
    return _pictures[id];
  }

  /// The picture called [id] is another one now.
  void forgetPicture(String id) {
    _pictures.remove(id);
    _reading.remove(id);
    _small.forget(id);
    drawnAgain++;
    notifyListeners();
  }

  Future<void> _mapOf(String id, ui.Image picture) async {
    final bytes = await picture.toByteData();
    if (bytes != null) {
      _seeThrough[id] = (bytes: bytes, width: picture.width, height: picture.height);
    }
  }

  // ---- the view

  Size? _space;
  double scale = 1;
  Offset origin = Offset.zero;
  double _fitScale = 1;
  double get fitScale => _fitScale;
  Offset _fitOrigin = Offset.zero;
  bool get zoomed => (scale / _fitScale - 1).abs() > 0.01 || (origin - _fitOrigin).distance > 2;

  /// The page may be seen on all of [space], and fits in what isn't [covered] by bars.
  void roomIs(Size space, [EdgeInsets covered = EdgeInsets.zero]) {
    if (space == _space && covered == _covered) return;
    _space = space;
    _covered = covered;
    fit(tell: false);
  }

  EdgeInsets _covered = EdgeInsets.zero;
  Rect get _free => _covered.deflateRect(Offset.zero & (_space ?? Size.zero));

  void fit({bool tell = true}) {
    final space = _free;
    final page = book.page;
    _fitScale = math.min((space.width - 12) / page.width, (space.height - 14) / page.height);
    _fitOrigin =
        space.topLeft +
        Offset(
          (space.width - page.width * _fitScale) / 2,
          (space.height - page.height * _fitScale) / 2,
        );
    scale = _fitScale;
    origin = _fitOrigin;
    if (tell) notifyListeners();
  }

  Offset toPage(Offset screen) => (screen - origin) / scale;
  Offset toScreen(Offset page) => page * scale + origin;

  /// So that [thing] isn't under what covers the top of the page, down to [covered].
  void showBelow(double covered, Thing thing) {
    final top = toScreen(thing.bounds.topLeft).dy;
    if (top < covered) {
      origin += Offset(0, covered - top);
      notifyListeners();
    }
  }

  // ---- tools

  Tool tool = Tool.hand;
  bool selecting = false;

  /// The hand is out: a finger changes nothing but what's chosen, and a tap chooses.
  bool get looking => (tool == Tool.hand || _lent) && !selecting;

  /// The tool came out by itself, for the thing tapped with the hand. It goes back with it:
  /// until something is picked for it, a finger beside the thing still moves the page.
  bool _lent = false;

  void _lend() {
    final tools = {
      for (final thing in chosenThings)
        switch (thing) {
          Tape() => Tool.washi,
          Sticker() || Photo() => Tool.stickers,
          Frame() => Tool.frames,
          Ink() => Tool.pens,
          Words() => Tool.words,
        },
    };
    tool = tools.length == 1 ? tools.single : Tool.hand;
    _lent = tool != Tool.hand;
  }

  @override
  void notifyListeners() {
    if (_lent && chosen.isEmpty) {
      _lent = false;
      tool = Tool.hand;
    }
    super.notifyListeners();
  }

  /// Nothing chosen any more.
  void letGo() {
    message = null;
    chosen = {};
    notifyListeners();
  }

  String roll = allRolls.first.id;
  double tapeWidth = 15;
  bool bendy = false;

  /// How the next strips are cut, and which end is being chosen for: null is both.
  (TapeEnd, TapeEnd) tapeEnds = tornEnds;
  int? endAt;

  /// The strip that's chosen, else the next ones.
  (TapeEnd, TapeEnd) get endsNow => switch (chosenThings.whereType<Tape>().firstOrNull) {
    final tape? => tape.ends,
    null => tapeEnds,
  };

  /// Cuts the strips that are chosen like that, and those still to come.
  void cutEnds(TapeEnd end) {
    (TapeEnd, TapeEnd) cut((TapeEnd, TapeEnd) old) => switch (endAt) {
      0 => (end, old.$2),
      1 => (old.$1, end),
      _ => (end, end),
    };
    final tapes = [
      for (final thing in chosenThings)
        if (thing is Tape && !thing.locked) thing,
    ];
    tapeEnds = cut(endsNow);
    if (tapes.isEmpty) return notifyListeners();
    _act(() => _replace({for (final tape in tapes) tape.id: tape.cut(cut(tape.ends))}));
  }

  Nib nib = Nib.pencil;
  bool erasing = false;

  /// What's on the stamp: the name of a picture, or `bar` or `round` for the day it is.
  String stamp = 'round';
  String get stampPrint =>
      stamp == 'bar' || stamp == 'round' ? '$stamp:${stampedDay(DateTime.now())}' : stamp;
  double nibSize = 1;
  final Map<Nib, Color> inks = {
    Nib.pencil: const Color(0xFFD9574A),
    Nib.pen: const Color(0xFF2B211B),
    Nib.brush: const Color(0xFF4F7FA8),
    Nib.paint: const Color(0xFF8FC3D0),
    Nib.marker: const Color(0xFFF5C93F),
    Nib.fountain: const Color(0xFF2B211B),
    Nib.dashes: const Color(0xFFD9574A),
    Nib.crayon: const Color(0xFF7FA06B),
    Nib.neon: const Color(0xFFF2937E),
    Nib.soft: const Color(0xFFA08BE0),
    Nib.glossy: const Color(0xFF8FC3D0),
    Nib.sponge: const Color(0xFFF2937E),
    Nib.stamp: const Color(0xFF4F7FA8),
  };

  /// Boxes are drawn from corner to corner.
  bool boxing = false;

  /// A shape is drawn by hand.
  bool shaping = false;
  Color frameColor = const Color(0xFF84492A);
  Blend? frameBlend;
  WordStyle wordStyle = const WordStyle();

  String? message;

  /// [next] in hand, or without one: to choose with. What's chosen stays so if it's of its kind.
  void take(Tool? next) {
    final fits = switch (next) {
      Tool.words => chosenThings.every((thing) => thing is Words),
      Tool.frames => chosenThings.every((thing) => thing is Frame),
      Tool.hand || null => true,
      _ => false,
    };
    use(() {
      _lent = false;
      boxing = false;
      shaping = false;
      selecting = next == null;
      if (next != null) tool = next;
    }, keepChoice: fits);
  }

  void use(VoidCallback change, {bool keepChoice = false}) {
    change();
    message = null;
    if (!keepChoice) {
      chosen = {};
      _lent = false;
    }
    notifyListeners();
  }

  void tell(String text) {
    message = text;
    notifyListeners();
  }

  double left(String roll) =>
      shelf.left(roll, open: ready ? _tapeNow : shelf.tapeOn(_open), pro: pro, on: _open);
  Map<String, double> get _tapeNow => Leaf(things: things).tape;

  // ---- what's chosen

  Set<String> chosen = {};
  List<Thing> get chosenThings => [
    for (final thing in things)
      if (chosen.contains(thing.id)) thing,
  ];
  Thing? get single => chosen.length == 1 ? chosenThings.firstOrNull : null;

  /// Choosing one of a group is choosing all of it.
  void choose(Iterable<Thing> all) {
    final groups = {for (final thing in all) ?thing.group};
    chosen = {
      for (final thing in all) thing.id,
      for (final thing in things)
        if (groups.contains(thing.group)) thing.id,
    };
  }

  /// Shows where all are that [wanted] says yes to: they're chosen, with the whole page in sight.
  void find(bool Function(Thing thing) wanted) {
    fit();
    use(() {
      tool = Tool.hand;
      selecting = false;
      chosen = {
        for (final thing in things)
          if (wanted(thing)) thing.id,
      };
    }, keepChoice: true);
  }

  /// The box around all that's chosen.
  Rect? get chosenBounds {
    final all = chosenThings;
    if (all.isEmpty) return null;
    return all
        .skip(1)
        .fold<Rect>(all.first.bounds, (box, thing) => box.expandToInclude(thing.bounds));
  }

  /// Where it's taken by to turn or size it.
  List<Offset> get handles => switch (single) {
    null => switch (chosenBounds) {
      null => const [],
      final box => [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft],
    },
    Tape(:final line) => [line.first, line.last],
    final Thing thing => thing.corners,
  };

  void _replace(Map<String, Thing> changed) =>
      things = [for (final thing in things) changed[thing.id] ?? thing];

  void _act(VoidCallback change) {
    if (chosen.isEmpty) return;
    _remember();
    message = null;
    change();
    _changed();
  }

  void toFront() => _act(() {
    things = [...things.where((one) => !chosen.contains(one.id)), ...chosenThings];
  });

  void toBack() => _act(() {
    things = [...chosenThings, ...things.where((one) => !chosen.contains(one.id))];
  });

  void remove() => _act(() {
    things = [...things.where((one) => !chosen.contains(one.id))];
    unawaited(HapticFeedback.lightImpact());
  });

  bool get allLocked => chosenThings.every((thing) => thing.locked);
  void lock() => _act(() {
    final locked = !allLocked;
    _replace({for (final thing in chosenThings) thing.id: thing.marked(locked: locked)});
  });

  bool get isGroup {
    final all = chosenThings;
    return all.length > 1 &&
        all.first.group != null &&
        all.every((thing) => thing.group == all.first.group);
  }

  void groupOrPart() => _act(() {
    final group = isGroup ? null : freshId();
    final all = [for (final thing in chosenThings) thing.marked(group: () => group)];
    things = group == null
        ? things
        : [...things.where((one) => !chosen.contains(one.id)), ...chosenThings];
    _replace({for (final thing in all) thing.id: thing});
  });

  void duplicate() {
    final need = <String, double>{};
    for (final thing in chosenThings) {
      if (thing is Tape) need[thing.roll] = (need[thing.roll] ?? 0) + thing.length;
    }
    for (final MapEntry(key: roll, value: length) in need.entries) {
      if (length > left(roll)) {
        onRollEmpty?.call(roll);
        return;
      }
    }
    _act(() {
      final groups = <String, String>{};
      final copies = [
        for (final thing in chosenThings)
          thing
              .marked(
                id: freshId(),
                locked: false,
                printed: false,
                group: () => switch (thing.group) {
                  null => null,
                  final group => groups[group] ??= freshId(),
                },
              )
              .moved(Offset.zero, const Offset(6, 6)),
      ];
      things = [...things, ...copies];
      chosen = {for (final copy in copies) copy.id};
      _keepOnPaper();
    });
  }

  /// Nothing gets lost past the edge: some of what was moved stays in reach.
  void _keepOnPaper() {
    final box = chosenBounds;
    if (box == null) return;
    final page = book.page;
    final (x, y) = (math.min(8.0, box.width * 0.6), math.min(8.0, box.height * 0.6));
    final by = Offset(
      box.right < x
          ? x - box.right
          : box.left > page.width - x
          ? page.width - x - box.left
          : 0,
      box.bottom < y
          ? y - box.bottom
          : box.top > page.height - y
          ? page.height - y - box.top
          : 0,
    );
    if (by == Offset.zero) return;
    _replace({for (final thing in chosenThings) thing.id: thing.moved(Offset.zero, by)});
  }

  // ---- adding

  Offset get _middle {
    final page = book.page;
    final spot = toPage(_free.center);
    final dice = math.Random();
    return Offset(
      spot.dx.clamp(20, page.width - 20) + (dice.nextDouble() - 0.5) * 24,
      spot.dy.clamp(20, page.height - 20) + (dice.nextDouble() - 0.5) * 24,
    );
  }

  double get _tilt => (math.Random().nextDouble() - 0.5) * 0.24;

  void _add(Thing thing) {
    _remember();
    message = null;
    things = [...things, thing];
    chosen = {thing.id};
    unawaited(HapticFeedback.selectionClick());
    _changed();
  }

  /// Of several that come at once, [beside] is the number of this one: they don't cover
  /// each other.
  void addSticker(String picture, double ratio, {int beside = 0}) {
    final page = book.page;
    // Past the edge it goes on at the other side.
    double within(double at, double long) => 20 + (at - 20) % math.max(1, long - 40);
    var spot = _middle;
    if (beside > 0) {
      spot += Offset(beside % 3 * 34, beside ~/ 3 * 40);
      spot = Offset(within(spot.dx, page.width), within(spot.dy, page.height));
    }
    _add(
      Sticker(
        id: freshId(),
        picture: picture,
        pose: Pose(spot, turn: _tilt),
        size: ratio > 1 ? Size(38 / ratio, 38) : Size(38, 38 * ratio),
      ),
    );
  }

  /// A whole photo, as large as looks well on the page; [ratio] is its height to its width.
  void addPhoto(String picture, double ratio) {
    final page = book.page;
    var wide = math.min(page.width * 0.56, 84.0);
    if (wide * ratio > page.height * 0.5) wide = page.height * 0.5 / ratio;
    const look = PhotoLook.print;
    tool = Tool.stickers;
    _add(
      Photo(
        id: freshId(),
        picture: picture,
        pose: Pose(_middle, turn: _tilt * 0.4),
        size: look.around(Size(wide, wide * ratio)),
      ),
    );
  }

  /// The colour for the pen in hand, and for the lines or the stamp that's chosen.
  void inkColour(Color color) {
    erasing = false;
    final all = chosenThings.whereType<Ink>();
    // Another pen than what's chosen was drawn with keeps its own.
    if (all.every((ink) => ink.strokes.first.nib == nib)) inks[nib] = color;
    if (all.isEmpty) {
      notifyListeners();
      return;
    }
    _act(() {
      _replace({
        for (final ink in all.toList())
          ink.id: ink.keeping([for (final stroke in ink.strokes) stroke.coloured(color)]),
      });
    });
  }

  /// Another look or part for the photo that's chosen.
  void dressPhoto({PhotoLook? look, Rect? part, double? tilt, double? ratio}) {
    if (single case final Photo photo) {
      _act(
        () => _replace({photo.id: photo.dressed(look: look, part: part, tilt: tilt, ratio: ratio)}),
      );
    }
  }

  /// What was last looked through in the sheet with all of a tool's things.
  final Map<Tool, String> lastKind = {};

  void addFrame(FrameForm form) => _add(
    Frame(
      id: freshId(),
      form: form,
      pose: Pose(_middle),
      size: form.size,
      filled: frameColor,
      blend: frameBlend,
    ),
  );

  /// The colour for what's chosen, or for what comes next.
  void colour(Color color) {
    final frames = chosenThings.whereType<Frame>();
    if (tool == Tool.frames && frames.isNotEmpty) {
      _act(() {
        _replace({
          for (final frame in frames)
            frame.id: frame.filled == null
                ? frame.coloured(line: () => color)
                : frame.coloured(filled: () => color),
        });
      });
    }
    frameColor = color;
    notifyListeners();
  }

  /// The second colour for what's chosen and for what comes next; none for one colour.
  void blendTo(Blend? blend) {
    final frames = chosenThings.whereType<Frame>();
    if (frames.isNotEmpty) {
      _act(() {
        _replace({
          for (final frame in frames)
            // Only what's filled can go from one colour to another.
            frame.id: frame.filled == null
                ? frame.coloured(filled: () => frame.line, line: () => null, blend: () => blend)
                : frame.coloured(blend: () => blend),
        });
      });
    }
    frameBlend = blend;
    notifyListeners();
  }

  /// Only the line of the chosen frames, or filled again.
  void hollow() => _act(() {
    _replace({
      for (final frame in chosenThings.whereType<Frame>())
        frame.id: frame.filled == null
            ? frame.coloured(filled: () => frame.line, line: () => null)
            : frame.coloured(line: () => frame.filled, filled: () => null),
    });
  });

  void styleWords(WordStyle Function(WordStyle style) change) {
    wordStyle = change(wordStyle);
    final words = chosenThings.whereType<Words>();
    if (words.isEmpty) {
      notifyListeners();
      return;
    }
    _act(() {
      _replace({for (final one in words) one.id: _set(one, style: change(one.style))});
    });
  }

  /// [words] with its box made to fit, its top left corner staying where it is.
  Words _set(Words words, {String? text, WordStyle? style, double? width}) {
    final fitted = width == null && words.fitted;
    final size = wordsSize(
      text ?? words.text,
      style ?? words.style,
      width: fitted ? null : width ?? words.size.width,
      room: book.width - 16,
    );
    final corner = Offset(words.size.width - size.width, words.size.height - size.height) / 2;
    return words.changed(
      text: text,
      style: style,
      size: size,
      fitted: fitted,
      pose: Pose(words.pose.outside(-corner), turn: words.pose.turn, scale: words.pose.scale),
    );
  }

  // Words being typed: one step back for all of it, however long it takes.
  void beginWords(Offset? at) {
    final style = wordStyle;
    final size = wordsSize('', style);
    final spot = at ?? _middle;
    final words = Words(
      id: freshId(),
      text: '',
      style: style,
      pose: Pose(spot + Offset(size.width / 2, 0)),
      size: size,
    );
    _remember();
    things = [...things, words];
    chosen = {words.id};
    notifyListeners();
    onWrite?.call(words, fresh: true);
  }

  void editWords(Words words) {
    _remember();
    onWrite?.call(words, fresh: false);
  }

  void type(String text) {
    if (single case final Words words) {
      _replace({words.id: _set(words, text: text)});
      notifyListeners();
    }
  }

  void endWords() {
    if (single case final Words words when words.text.trim().isEmpty) {
      things = [...things.where((one) => one.id != words.id)];
    }
    if (_undo.lastOrNull case final before? when listEquals(before.things, things)) {
      _undo.removeLast();
    }
    if (_space != null) fit(tell: false);
    _changed();
  }

  // ---- what lies under the finger

  bool _onIt(Thing thing, Offset point, double near) {
    switch (thing) {
      case Tape():
        return distanceTo(thing.line, point) < thing.width / 2 + near;
      case Ink():
        final spot = thing.pose.inside(point);
        return thing.strokes.any((one) => one.touches(spot, near / thing.pose.scale + 0.6));
      case Boxed():
        final spot = thing.pose.inside(point);
        final reach = near / thing.pose.scale;
        final (x, y) = (spot.dx.abs(), spot.dy.abs());
        if (x > thing.size.width / 2 + reach || y > thing.size.height / 2 + reach) return false;
        if (thing is Frame && thing.drawn != null) {
          final loop = thing.outline!;
          return distanceTo([...loop, loop.first], spot) < reach + 1.5 / thing.pose.scale ||
              thing.filled != null && (Path()..addPolygon(loop, true)).contains(spot);
        }
        // An empty box is taken by its edge, so what's in it can be reached.
        if (thing is Frame && thing.filled == null) {
          final edge = 3 / thing.pose.scale;
          return x > thing.size.width / 2 - edge || y > thing.size.height / 2 - edge;
        }
        if (thing is! Sticker || near > 0) return true;
        final map = _seeThrough[thing.picture];
        if (map == null) return true;
        final column = ((spot.dx / thing.size.width + 0.5) * map.width).floor();
        final row = ((spot.dy / thing.size.height + 0.5) * map.height).floor();
        if (column < 0 || row < 0 || column >= map.width || row >= map.height) return false;
        return map.bytes.getUint8((row * map.width + column) * 4 + 3) > 40;
    }
  }

  /// All that's there, the topmost first; or else what the finger only just missed.
  List<Thing> under(Offset point, {bool lockedToo = false}) {
    final free = [
      for (final thing in things.reversed)
        if (lockedToo || !thing.locked) thing,
    ];
    final sure = [...free.where((thing) => _onIt(thing, point, 0))];
    return sure.isNotEmpty ? sure : [...free.where((thing) => _onIt(thing, point, 9 / scale))];
  }

  /// A tap takes the topmost; once more in the same place, the one below it.
  void _tapped(Offset point) {
    var there = under(point);
    if (there.isEmpty) there = under(point, lockedToo: true);
    if (selecting) {
      if (there.isEmpty) {
        chosen = {};
      } else if (chosen.contains(there.first.id)) {
        final group = there.first.group;
        choose([
          for (final thing in chosenThings)
            if (thing.id != there.first.id && (group == null || thing.group != group)) thing,
        ]);
      } else {
        choose([...chosenThings, there.first]);
      }
      return;
    }
    if (there.isEmpty) {
      chosen = {};
      // These have nothing to do on the page itself.
      if (tool == Tool.stickers || tool == Tool.frames) tool = Tool.hand;
      return;
    }
    final index = there.indexWhere((thing) => chosen.contains(thing.id));
    choose([there[(index + 1) % there.length]]);
  }

  // ---- fingers

  final Map<int, Offset> _fingers = {};
  _Doing _doing = _Doing.nothing;
  int _finger = -1;
  Offset _start = Offset.zero; // on the page
  Offset _startScreen = Offset.zero;
  Thing? _over;
  Timer? _hold;
  bool _marked = false;
  List<Thing> _before = const [];
  int _end = 0;
  Offset _center = Offset.zero;

  /// Shown while it's being made: tape being pulled, a line, a box, the box to pick with.
  Tape? pulled;
  Stroke? drawing;
  Rect? framing;
  List<Offset>? shape;
  bool _neat = false;
  Rect? picking;
  bool _rollEnded = false;
  List<Offset> _path = [];

  // Two fingers: a pinch, or a tap to undo (three: to redo).
  int _most = 0;
  bool _tapping = false;
  Duration _since = Duration.zero;
  final Map<int, Offset> _began = {};
  (Offset, Offset)? _pinch; // on the page if it's what's chosen, else on the screen
  bool _pinchesThings = false;
  double _pinchScale = 1;
  Offset _pinchAt = Offset.zero;

  /// A stylus was used: from then on fingers only move the page.
  bool _stylus = false;

  /// The page itself is being moved.
  bool get zooming => _doing == _Doing.sliding || _pinch != null && !_pinchesThings;

  bool get busy => _doing != _Doing.nothing || _pinch != null;

  /// Things that are drawn above the page while they're moved.
  bool get lifting => _marked && (_doing == _Doing.moving || _doing == _Doing.corner);

  void down(int id, Offset at, Duration time, PointerDeviceKind kind, double pressure) {
    if (!ready) return;
    if (kind == PointerDeviceKind.stylus) {
      _stylus = true;
      _fingers.clear();
    }
    _fingers[id] = at;
    if (_fingers.length == 1) {
      _most = 1;
      _since = time;
      _tapping = true;
      _began.clear();
    }
    _began[id] = at;
    _most = math.max(_most, _fingers.length);
    if (_fingers.length == 1) {
      _one(id, at, kind, pressure);
    } else if (_fingers.length == 2) {
      _cancel();
      _beginPinch();
    }
    notifyListeners();
  }

  void _one(int id, Offset screen, PointerDeviceKind kind, double pressure) {
    final point = toPage(screen);
    _finger = id;
    _start = point;
    _startScreen = screen;
    _marked = false;
    _before = things;
    _over = null;
    _doing = _Doing.waiting;
    final finger = kind == PointerDeviceKind.touch;
    if (_stylus && finger && !looking) return;

    // The handles of what's chosen, unless something small is taken in the middle.
    if (chosen.isNotEmpty && !chosenThings.every((thing) => thing.locked)) {
      final all = handles;
      final inside = _within(point);
      for (final (index, handle) in all.indexed) {
        if ((toScreen(handle) - screen).distance > (inside ? 12 : 25)) continue;
        if (single is Tape) {
          _doing = _Doing.end;
          _end = index;
        } else {
          _doing = _Doing.corner;
          _center = chosenBounds!.center;
        }
        return;
      }
      if (inside) {
        _doing = _Doing.moving;
        return;
      }
    }
    if (looking) {
      _doing = _Doing.sliding;
      return;
    }
    if (!selecting) {
      if (tool == Tool.frames && boxing) {
        _doing = _Doing.framing;
        return;
      }
      if (tool == Tool.frames && shaping) {
        chosen = {};
        _doing = _Doing.shaping;
        _neat = false;
        shape = [point];
        return;
      }
      if (tool == Tool.pens) {
        chosen = {};
        if (erasing) {
          _doing = _Doing.erasing;
          _rub(point);
        } else {
          _doing = _Doing.drawing;
          _pressed = finger ? null : [pressure];
          _path = [point];
          drawing = _stroke();
        }
        return;
      }
    }
    final there = under(point);
    _over = there.firstOrNull;
    if (_over case final over? when !selecting) {
      _hold = Timer(const Duration(milliseconds: 380), () {
        choose([over]);
        _doing = _Doing.moving;
        message = tr('Peeled off. Move it, or drop it off the page.');
        _peeled = true;
        unawaited(HapticFeedback.mediumImpact());
        notifyListeners();
      });
    }
  }

  bool _peeled = false;
  List<double>? _pressed;

  Stroke _stroke() => Stroke(
    nib: nib,
    color: inks[nib]!,
    size: nibSize,
    points: _path,
    pressures: _pressed,
    seed: _start.dx.round() * 31 + _start.dy.round(),
    print: nib == Nib.stamp ? stampPrint : null,
  );

  bool _within(Offset point) => switch (single) {
    final Boxed thing => () {
      final spot = thing.pose.inside(point);
      return spot.dx.abs() < thing.size.width / 2 && spot.dy.abs() < thing.size.height / 2;
    }(),
    final Tape tape => _onIt(tape, point, 0),
    null => chosenBounds?.contains(point) ?? false,
  };

  void move(int id, Offset at, double pressure) {
    final before = (message, lifting, busy, zoomed, chosen);
    _move(id, at, pressure);
    before == (message, lifting, busy, zoomed, chosen) ? hand.value++ : notifyListeners();
  }

  void _move(int id, Offset at, double pressure) {
    if (!_fingers.containsKey(id)) return;
    _fingers[id] = at;
    if ((at - _began[id]!).distance > 14) _tapping = false;
    if (_pinch != null) {
      if (!_tapping && _fingers.length >= 2) _pinched();
      return;
    }
    if (id != _finger || _doing == _Doing.nothing) return;
    if (_doing == _Doing.sliding) {
      if (!_tapping) _zoom(at, _start, scale);
      return;
    }
    final point = toPage(at);
    final far = (at - _startScreen).distance;
    if (_doing == _Doing.waiting) {
      if (far < 7) return;
      _hold?.cancel();
      _begin();
      if (_doing == _Doing.nothing) return;
    }
    switch (_doing) {
      case _Doing.pulling:
        _pull(point);
      case _Doing.drawing when nib == Nib.stamp:
        // Held over the page till it's let go.
        _path = [point];
        drawing = _stroke();
      case _Doing.drawing:
        if ((point - _path.last).distance < 0.18) return;
        _path = [..._path, point];
        _pressed = _pressed == null ? null : [..._pressed!, pressure];
        drawing = _stroke();
      case _Doing.erasing:
        _rub(point);
      case _Doing.framing:
        framing = Rect.fromPoints(_dot(_start), _dot(point));
      case _Doing.shaping:
        if (_neat || (point - shape!.last).distance < 0.6) return;
        shape = [...shape!, point];
        _hold?.cancel();
        // The finger rests: neat, then.
        _hold = Timer(const Duration(milliseconds: 550), () {
          final loop = shape;
          if (loop == null || loop.length < 8) return;
          shape = neatLoop(loop);
          _neat = true;
          unawaited(HapticFeedback.mediumImpact());
          notifyListeners();
        });
      case _Doing.picking:
        picking = Rect.fromPoints(_start, point);
      case _Doing.moving || _Doing.corner || _Doing.end:
        if (!_marked) {
          if (far < 4) return;
          _remember();
          _marked = true;
        }
        _carry(point);
      case _Doing.waiting || _Doing.sliding || _Doing.nothing:
        return;
    }
  }

  /// The finger is on its way: to do what?
  void _begin() {
    if (_stylus && _over == null) {
      _doing = _Doing.nothing;
      return;
    }
    if (selecting || tool != Tool.washi) {
      if (_over case final over?) {
        choose([over]);
        _doing = _Doing.moving;
      } else {
        _doing = selecting ? _Doing.picking : _Doing.nothing;
      }
      return;
    }
    if (left(roll) < 5) {
      _doing = _Doing.nothing;
      onRollEmpty?.call(roll);
      return;
    }
    chosen = {};
    message = tr('Let go to tear it off.');
    _doing = _Doing.pulling;
    _path = [_start];
    _rollEnded = false;
    pulled = Tape(
      id: freshId(),
      roll: roll,
      width: tapeWidth,
      seed: math.Random().nextInt(1 << 16) + 1,
      line: [_start, _start],
      ends: tapeEnds,
    );
  }

  bool _straight = false;

  void _pull(Offset point) {
    List<Offset> line;
    if (bendy) {
      // The tape trails behind the finger, so a shaking hand doesn't show.
      final lag = math.max(3.0, tapeWidth * 0.3);
      final way = point - _path.last;
      if (way.distance > lag + 0.8) {
        _path = [..._path, _path.last + way * ((way.distance - lag) / way.distance)];
      }
      line = _path.length > 1 ? easedLine(smoothLine(_path), tapeWidth) : [_start, point];
    } else {
      final way = point - _start;
      const quarter = math.pi / 2;
      final level = (way.direction / quarter).round() * quarter;
      final straight = way.distance > 8 && (way.direction - level).abs() < 0.07;
      if (straight && !_straight) unawaited(HapticFeedback.selectionClick());
      _straight = straight;
      line = [_start, straight ? _start + Offset.fromDirection(level, way.distance) : point];
    }
    final room = left(roll);
    final ended = lengthOf(line) > room;
    if (ended) {
      line = cutLine(line, room);
      if (!_rollEnded) {
        unawaited(HapticFeedback.heavyImpact());
        message = tr('That was the last of this roll.');
      }
    }
    if (!ended && room - lengthOf(line) < CanvasLimits.nearlyOut) {
      final rest = ((room - lengthOf(line)) / 10).ceil();
      message = tr('Only {rest} cm left.', {'rest': rest});
    }
    _rollEnded = ended;
    pulled = pulled!.along(line);
  }

  // Boxes keep to the dots of the paper, half a step at a time.
  Offset _dot(Offset point) =>
      Offset((point.dx / 2.5).round() * 2.5, (point.dy / 2.5).round() * 2.5);

  void _rub(Offset point) {
    final near = 1.6 * nibSize + 3 / scale;
    var rubbed = false;
    final kept = <Thing>[];
    for (final thing in things) {
      if (thing is! Ink || thing.locked) {
        kept.add(thing);
        continue;
      }
      final spot = thing.pose.inside(point);
      final left = [
        for (final stroke in thing.strokes)
          if (!stroke.touches(spot, near / thing.pose.scale)) stroke,
      ];
      if (left.length == thing.strokes.length) {
        kept.add(thing);
      } else {
        rubbed = true;
        if (left.isNotEmpty) kept.add(thing.keeping(left));
      }
    }
    if (!rubbed) return;
    if (!_marked) _remember();
    _marked = true;
    things = kept;
  }

  void _carry(Offset point) {
    final mine = {
      for (final thing in _before)
        if (chosen.contains(thing.id) && !thing.locked) thing.id: thing,
    };
    switch (_doing) {
      case _Doing.moving:
        _replace(mine.map((id, thing) => MapEntry(id, thing.moved(_start, point))));
      case _Doing.corner:
        final (from, to) = (_start - _center, point - _center);
        final size = (to.distance / math.max(1, from.distance)).clamp(0.12, 8.0);
        var turn = to.direction - from.direction;
        final whole = switch (mine.values.toList()) {
          [final Boxed only] => only.pose.turn,
          _ => 0.0,
        };
        // Upright again when it's nearly so.
        final level = ((whole + turn) / (math.pi / 2)).round() * (math.pi / 2) - whole;
        if ((turn - level).abs() < 0.06) turn = level;
        _replace(
          mine.map(
            (id, thing) => MapEntry(id, thing.moved(_center, _center, scale: size, turn: turn)),
          ),
        );
      case _Doing.end:
        if (mine.values.firstOrNull case final Tape tape) {
          final fixed = _end == 0 ? tape.line.last : tape.line.first;
          var line = tape.line.length == 2
              ? (_end == 0 ? [point, fixed] : [fixed, point])
              : [
                  for (final spot in tape.line)
                    () {
                      final from = (_end == 0 ? tape.line.first : tape.line.last) - fixed;
                      final to = point - fixed;
                      return carried(
                        spot,
                        fixed,
                        fixed,
                        to.distance / math.max(1, from.distance),
                        to.direction - from.direction,
                      );
                    }(),
                ];
          // No longer than what's left on the roll.
          final others = Map.of(_tapeNow);
          others[tape.roll] = (others[tape.roll] ?? 0) - (single! as Tape).length;
          final room = math.max(tape.length, shelf.left(tape.roll, open: others, pro: pro));
          if (lengthOf(line) > room) {
            line = _end == 0
                ? cutLine([...line.reversed], room).reversed.toList()
                : cutLine(line, room);
          }
          if (lengthOf(line) > 4) _replace({tape.id: tape.along(line)});
        }
      case _:
        return;
    }
  }

  ({String id, DateTime at})? _lastInk;

  void up(int id, Offset at, Duration time) {
    if (_fingers.remove(id) == null) return;
    if (_pinch != null) {
      if (looking && !_pinchesThings && _fingers.length == 1) {
        // The finger that stays goes on moving the page.
        final MapEntry(:key, :value) = _fingers.entries.single;
        _pinch = null;
        _finger = key;
        _start = toPage(value);
        _doing = _Doing.sliding;
        _tapping = false;
        notifyListeners();
        return;
      }
      if (_fingers.isEmpty) {
        final things = _pinchesThings;
        _pinch = null;
        if (_tapping && time - _since < const Duration(milliseconds: 420)) {
          final back = _most == 2;
          final any = back ? canUndo : canRedo;
          back ? undo() : redo();
          if (any) {
            unawaited(HapticFeedback.selectionClick());
            message = back ? tr('Undone.') : tr('Redone.');
          }
        } else if (things && _marked) {
          _keepOnPaper();
          _changed();
        }
      }
      _doing = _Doing.nothing;
      notifyListeners();
      return;
    }
    if (id != _finger) return;
    _hold?.cancel();
    final point = toPage(at);
    final did = _doing;
    _doing = _Doing.nothing;
    switch (did) {
      case _Doing.pulling:
        final tape = pulled!;
        pulled = null;
        final ended = _rollEnded;
        final page = Offset.zero & book.page;
        if (tape.length < 6 || !tape.line.any(page.inflate(tape.width / 2).contains)) {
          message = tr('Pull a longer strip on the page.');
        } else {
          _remember();
          things = [...things, tape];
          if (!ended) message = null;
          unawaited(HapticFeedback.mediumImpact());
          _changed();
        }
      case _Doing.drawing:
        final stroke = _stroke();
        drawing = null;
        if (stroke.nib == Nib.stamp || stroke.nib == Nib.sponge) {
          unawaited(HapticFeedback.lightImpact());
        }
        _ink(stroke);
        if (stroke.nib == Nib.stamp) {
          // It can be sized and moved right away, and the next touch doesn't stamp again.
          chosen = {things.last.id};
          _lent = true;
        }
      case _Doing.erasing:
        if (_marked) _changed();
      case _Doing.framing:
        final box = framing;
        framing = null;
        if (box == null || box.width < 4 || box.height < 4) {
          message = tr('Drag a little further.');
        } else {
          _remember();
          things = [
            ...things,
            Frame(id: freshId(), pose: Pose(box.center), size: box.size, line: frameColor),
          ];
          unawaited(HapticFeedback.selectionClick());
          _changed();
        }
      case _Doing.shaping:
        final loop = shape!;
        shape = null;
        _keepShape(_neat ? loop : smoothLoop(loop));
      case _Doing.picking:
        final box = picking;
        picking = null;
        if (box != null) {
          choose([
            for (final thing in things)
              if (!thing.locked && thing.bounds.overlaps(box)) thing,
          ]);
        }
      case _Doing.moving || _Doing.corner || _Doing.end:
        final page = Offset.zero & book.page;
        if (!_marked) {
          if (did == _Doing.moving && !_peeled) _touched(_start);
        } else if (_peeled && !page.contains(point)) {
          things = [...things.where((one) => !chosen.contains(one.id))];
          message = tr('Thrown away. Undo brings it back.');
          _changed();
        } else {
          if (_peeled) message = null;
          _keepOnPaper();
          _changed();
        }
      case _Doing.waiting:
        _touched(_start);
      case _Doing.sliding:
        if (_tapping && time - _since < const Duration(milliseconds: 500)) _touched(_start);
      case _Doing.nothing:
        break;
    }
    _peeled = false;
    _marked = false;
    notifyListeners();
  }

  /// [loop] on the page as a shape, chosen: so its colour can be set right away.
  void _keepShape(List<Offset> loop) {
    var box = Rect.fromPoints(loop.first, loop.first);
    for (final point in loop) {
      box = box.expandToInclude(Rect.fromPoints(point, point));
    }
    if (loop.length < 3 || box.width < 4 || box.height < 4) {
      message = tr('Draw the shape a little larger.');
      return;
    }
    shaping = false;
    _add(
      Frame(
        id: freshId(),
        pose: Pose(box.center),
        size: box.size,
        filled: frameColor,
        blend: frameBlend,
        drawn: [
          for (final point in loop)
            Offset(
              (point.dx - box.center.dx) / box.width * 100,
              (point.dy - box.center.dy) / box.height * 100,
            ),
        ],
      ),
    );
  }

  void _touched(Offset point) {
    if (looking) {
      // What's printed on the page isn't taken by looking around.
      final there = under(point).firstOrNull;
      if (there == null) {
        chosen = {};
      } else if (there is Words && single?.id == there.id) {
        editWords(there);
      } else {
        _tapped(point);
        _lend();
      }
      return;
    }
    if (tool == Tool.words && !selecting) {
      final words = under(point).whereType<Words>().firstOrNull;
      if (words == null) {
        if (chosen.isNotEmpty) {
          chosen = {};
        } else if ((Offset.zero & book.page).contains(point)) {
          beginWords(point);
        }
      } else if (chosen.contains(words.id) && chosen.length == 1) {
        editWords(words);
      } else {
        choose([words]);
      }
      return;
    }
    _tapped(point);
  }

  /// Lines drawn soon after each other and close by are one thing, like a word.
  void _ink(Stroke stroke) {
    _remember();
    message = null;
    final last = _lastInk;
    final now = DateTime.now();
    final top = things.lastOrNull;
    if (last != null &&
        top is Ink &&
        // Every stamp is one of its own.
        stroke.nib != Nib.stamp &&
        top.id == last.id &&
        top.pose.turn == 0 &&
        top.pose.scale == 1 &&
        now.difference(last.at) < const Duration(milliseconds: 1800) &&
        top.strokes.first.nib == stroke.nib &&
        top.bounds.inflate(12).overlaps(stroke.bounds)) {
      things = [
        ...things.take(things.length - 1),
        Ink.drawn(top.id, [...top.onPage, stroke]),
      ];
      _lastInk = (id: top.id, at: now);
    } else {
      final ink = Ink.drawn(freshId(), [stroke]);
      things = [...things, ink];
      _lastInk = (id: ink.id, at: now);
    }
    _changed();
  }

  void cancelPointer(int id) {
    _fingers.remove(id);
    _cancel();
    if (_fingers.isEmpty) _pinch = null;
    notifyListeners();
  }

  /// Another finger came down, or the system took over: as if the first never did.
  void _cancel() {
    _hold?.cancel();
    if (_marked) {
      things = _undo.isEmpty ? _before : _undo.removeLast().things;
    }
    pulled = null;
    drawing = null;
    framing = null;
    shape = null;
    picking = null;
    _marked = false;
    _peeled = false;
    _doing = _Doing.nothing;
  }

  void _beginPinch() {
    final [a, b, ...] = _fingers.values.toList();
    final (p, q) = (toPage(a), toPage(b));
    _before = things;
    _marked = false;
    _pinchesThings = chosen.isNotEmpty && !allLocked && [p, q, (p + q) / 2].any(_within);
    _pinch = _pinchesThings ? (p, q) : (a, b);
    _pinchScale = scale;
    _pinchAt = (p + q) / 2;
  }

  void _pinched() {
    final (a, b) = _pinch!;
    final [x, y, ...] = _fingers.values.toList();
    if (_pinchesThings) {
      final (p, q) = (toPage(x), toPage(y));
      if (!_marked) {
        _remember();
        _marked = true;
      }
      final size = ((q - p).distance / math.max(1, (b - a).distance)).clamp(0.12, 8.0);
      final turn = (q - p).direction - (b - a).direction;
      _replace({
        for (final thing in _before)
          if (chosen.contains(thing.id) && !thing.locked)
            thing.id: thing.moved((a + b) / 2, (p + q) / 2, scale: size, turn: turn),
      });
    } else {
      _zoom((x + y) / 2, _pinchAt, _pinchScale * (y - x).distance / math.max(1, (b - a).distance));
    }
  }

  void _zoom(Offset at, Offset point, double size) {
    scale = size.clamp(_fitScale * 0.7, _fitScale * 7);
    final space = _space!;
    final page = book.page * scale;
    final to = at - point * scale;
    origin = Offset(
      to.dx.clamp(60 - page.width, space.width - 60),
      to.dy.clamp(60 - page.height, space.height - 60),
    );
  }

  @override
  void dispose() {
    _hold?.cancel();
    _recorder?.dispose();
    _small.dispose();
    if (_saving != null) unawaited(save());
    if (_page.isNotEmpty) shelf.release(_page);
    hand.dispose();
    super.dispose();
  }
}
