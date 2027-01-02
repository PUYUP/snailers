import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/painting.dart';

import '../../i18n/tr.dart';
import 'fonts.dart';
import 'hand.dart';
import 'photo_cuts.dart';
import 'paint.dart';
import 'recording.dart';
import 'rolls.dart';
import 'plan_page.dart';
import 'recall.dart';
import 'recall_art.dart' show recallSticker;
import 'planner.dart' show Face, Faced, PlanEntry, Plans, emptyBox, faceKind, ofBoxes;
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
  side,
  end,
  picking,
}

typedef _State = ({List<Thing> things, Paper paper});

/// What's said when something can't be written down.
String get notKept => tr('This couldn’t be saved. Is your phone full?');

/// The open page and what fingers do to it. Fingers come in screen points, things lie in
/// millimetres; [scale] and [origin] are the view between them.
class CanvasEditor extends ChangeNotifier {
  CanvasEditor(this.shelf, {required this.pro, this.cover}) {
    shelf.arrived.addListener(_arrived);
  }

  /// The screen it's on is gone: what's still on its way comes to nothing.
  bool _closed = false;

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
      final came = await fetchFont(font, bold: bold);
      if (_closed) return;
      if (came) {
        drawnAgain++;
        notifyListeners();
      }
    }
  }

  /// Words in [font], once it's here. False if it can't be fetched.
  Future<bool> useFont(String font) async {
    final wanted = chosen;
    if (!await fetchFont(font)) return false;
    if (chosenThings.any((thing) => thing is Words && thing.style.bold)) {
      await fetchFont(font, bold: true);
    }
    if (_closed) return true;
    drawnAgain++;
    if (!ownFonts.contains(font)) {
      recentFonts
        ..remove(font)
        ..insert(0, font);
    }
    if (setEquals(wanted, chosen)) {
      styleWords((style) => style.copyWith(font: font));
    } else {
      // It wasn't meant for what's chosen by now.
      wordStyle = wordStyle.copyWith(font: font);
      notifyListeners();
    }
    return true;
  }

  Future<void> useBold(bool bold) async {
    final wanted = chosen;
    final font = switch (single) {
      final Words words => words.style.font,
      _ => wordStyle.font,
    };
    // Without internet the letters are thickened as they are.
    if (bold && await fetchFont(font, bold: true)) drawnAgain++;
    if (_closed || !setEquals(wanted, chosen)) return;
    styleWords((style) => style.copyWith(bold: bold));
  }

  /// What was picked from all there is, the last one first: at hand in the drawer.
  final List<String> recentFonts = [];
  final List<String> recentRolls = [];
  final List<String> recentStickers = [];
  final List<String> recentStamps = [];
  final List<FrameForm> recentForms = [];

  /// How many times a page was opened: someone can be on to the next one before this one is
  /// there.
  int _turn = 0;

  Future<void> load() async {
    final turn = ++_turn;
    bool late() => _closed || turn != _turn;
    _recorder?.close();
    ready = false;
    _mixing = null;
    final page = _open;
    if (shelf.coming.contains(page)) {
      // Made on another phone, and not on this one yet: it would look empty.
      notifyListeners();
      await shelf.onComing?.call(page).timeout(_patience, onTimeout: () {});
      if (late()) return;
    }
    // Held from before it's read, so nothing else is written on it from then on.
    shelf.hold(page);
    if (_page.isNotEmpty) shelf.release(_page);
    _page = page;
    final leaf = await shelf.read(page);
    if (late()) return;
    things = leaf.things;
    paper = leaf.paper;
    _kept = (things: things, paper: paper);
    chosen = {};
    _undo.clear();
    _redo.clear();
    _asleep.clear();
    _lastInk = null;
    message = null;
    _forgetPictures();
    // With all its pictures, or it would be painted again for each that comes.
    final reading = [for (final id in _needed) _reading[id] ??= _readPicture(id)];
    if (reading.isNotEmpty) {
      await Future.any([
        Future.wait(reading),
        Future<void>.delayed(const Duration(milliseconds: 700)),
      ]);
      if (late()) return;
    }
    _mapStickers();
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

  /// How long a page that's still on the server is waited for.
  static const _patience = Duration(seconds: 6);

  Recorder? _recorder;

  /// How long someone was at this page, and whether that's being counted right now.
  Duration get spent => _recorder?.spent ?? Duration.zero;
  bool get counting => _recorder?.running ?? false;

  /// The page that [things] are of, and what was on it when it was last written.
  String _page = '';
  _State? _kept;

  Timer? _saving;
  void _later([Duration time = const Duration(milliseconds: 1500)]) {
    _saving?.cancel();
    _saving = Timer(time, () {
      // Not under a moving finger.
      busy ? _later() : unawaited(save());
    });
  }

  /// Whether all of it is on the phone now. It isn't when there's no room left: then it's
  /// still here, and tried again.
  /// The page as it looks now, [wide] dots across.
  Future<ui.Image> seen(double wide) async {
    await save();
    final (image, whole: _) = await shelf.thumbs.draw(_page, book, wide, print: true, under: cover);
    return image;
  }

  Future<bool> save() async {
    _saving?.cancel();
    _saving = null;
    if (!ready) return true;
    final kept = _keep();
    shelf.atWork = kept;
    return kept;
  }

  Future<bool> _keep() async {
    // Its own page, also when another one was opened in the meantime.
    final page = _page;
    var now = (things: things, paper: paper);
    try {
      if (!identical(_kept?.things, now.things) || !identical(_kept?.paper, now.paper)) {
        if ((_kept?.things.isEmpty ?? false) && now.things.isNotEmpty) shelf.beginsNow(page);
        _kept = now;
        var leaf = Leaf(paper: now.paper, things: now.things);
        if (planIn(page) != null) {
          // What was written over or taken away there is changed in the planner as well.
          final (leaf: settled, :other) = await shelf.settled(page, leaf);
          leaf = settled;
          if (identical(_kept, now) && identical(things, now.things) && !busy) {
            final was = things;
            things = leaf.things;
            paper = leaf.paper;
            if (_steps[was] case final step? when !identical(was, things)) _steps[things] = step;
            if (identical(_offeredFor, was)) _offeredFor = things;
            _kept = now = (things: things, paper: paper);
            if (other) _mapStickers();
            if (!_closed) notifyListeners();
          }
        }
        await shelf.write(page, leaf);
      }
      if (!_closed) _recorder?.keep();
      await shelf.save();
      return true;
    } on Object catch (error) {
      debugPrint('journal: not kept: $error');
      if (identical(_kept, now)) _kept = null;
      if (_closed) return false;
      message = notKept;
      _later(const Duration(seconds: 10));
      notifyListeners();
      return false;
    }
  }

  /// The page that's about to be the open one, and how many were asked for: who turns fast is
  /// on to the next one before this one is there.
  String? _wanted;
  int _asked = 0;

  Future<void> open(String bookId, String pageId) async {
    final asked = ++_asked;
    _wanted = pageId;
    final kept = await save();
    if (_closed || asked != _asked) return;
    _wanted = null;
    if (!kept) return;
    shelf
      ..book = bookId
      ..page = pageId;
    // Only which page is open: that isn't worth staying for.
    await shelf.save().onError((_, _) {});
    if (!_closed) await load();
  }

  /// To the next page or the one before; past the last one there's a new one, if they want
  /// [more].
  Future<void> turn(int by, {bool more = true}) async {
    final pages = shelf.current.pages;
    final from = _wanted == null ? -1 : pages.indexOf(_wanted!);
    final to = (from < 0 ? pageIndex : from) + by;
    if (to < 0) return;
    if (to < pages.length) return open(shelf.book, pages[to]);
    // Of a planner there's one for each day, and it's there once something is on it.
    if (day != null) return;
    if (!more || !await save()) return;
    if (await _more([Leaf(paper: paper)]) case [final fresh]) await open(shelf.book, fresh);
  }

  /// Pages with [leaves] on them, after this one; null when there's no room for them.
  Future<List<String>?> _more(List<Leaf> leaves) async {
    try {
      return await shelf.insert(leaves);
    } on Object catch (error) {
      debugPrint('journal: no more pages: $error');
      if (!_closed) tell(notKept);
      return null;
    }
  }

  Color get lines => paper.isDark ? const Color(0xFFE9DDCB) : const Color(0xFF6B5443);

  /// [skeleton] on [count] pages: this one if it's empty, and new ones.
  Future<void> layOut(Skeleton skeleton, {int count = 1}) =>
      _layOut(skeleton.label, () => skeleton.build(book.page, lines), count);

  Future<void> layOutOwn(Layout layout, {int count = 1}) =>
      _layOut(layout.name, () => layout.on(book.page), count);

  /// This page as a layout to use again.
  Future<void> keepLayout(String name) async {
    final layout = Layout(id: freshId(), name: name, size: book.page, things: things);
    final kept = await shelf.keepLayout(layout).then((_) => true, onError: (_) => false);
    if (!_closed) tell(kept ? tr('Layout “{name}” saved.', {'name': name}) : notKept);
  }

  Future<void> _layOut(String label, List<Thing> Function() build, int count) async {
    final fresh = things.isEmpty ? count - 1 : count;
    final here = things.isEmpty;
    if (here) {
      _remember();
      things = build();
    }
    if (!await save()) return;
    if (fresh > 0) {
      final ids = await _more([
        for (var i = 0; i < fresh; i++) Leaf(paper: paper, things: build()),
      ]);
      if (ids == null) return;
      if (!here) await open(shelf.book, ids.first);
      if (_closed) return;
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

  // ---- mixing a colour

  /// As it all was before a colour was being mixed; null when none is.
  ({
    List<Thing> things,
    Paper paper,
    List<_State> undo,
    List<_State> redo,
    Map<Nib, Color> inks,
    Color frameColor,
    Blend? frameBlend,
    Color? frameEdge,
    double frameWide,
    WordStyle wordStyle,
  })?
  _mixing;
  bool get mixing => _mixing != null;

  void beginMix() {
    _mixing = (
      things: things,
      paper: paper,
      undo: [..._undo],
      redo: [..._redo],
      inks: {...inks},
      frameColor: frameColor,
      frameBlend: frameBlend,
      frameEdge: frameEdge,
      frameWide: frameWide,
      wordStyle: wordStyle,
    );
    message = null;
    notifyListeners();
  }

  /// [change] gives the colour as it's mixed so far. Each time anew to what there was before,
  /// and however often it's done it's one step back.
  void mixed(VoidCallback change) {
    final was = _mixing;
    if (was == null) return;
    things = was.things;
    paper = was.paper;
    change();
    _undo
      ..clear()
      ..addAll(was.undo);
    if (!identical(things, was.things) || !identical(paper, was.paper)) {
      _undo.add((things: was.things, paper: was.paper));
    }
  }

  void endMix({required bool keep}) {
    final was = _mixing;
    if (was == null) return;
    _mixing = null;
    if (keep) return notifyListeners();
    things = was.things;
    paper = was.paper;
    _undo
      ..clear()
      ..addAll(was.undo);
    _redo
      ..clear()
      ..addAll(was.redo);
    inks
      ..clear()
      ..addAll(was.inks);
    frameColor = was.frameColor;
    frameBlend = was.frameBlend;
    frameEdge = was.frameEdge;
    frameWide = was.frameWide;
    wordStyle = was.wordStyle;
    _changed();
  }

  void undo() => _step(_undo, _redo);
  void redo() => _step(_redo, _undo);

  void _step(List<_State> from, List<_State> to) {
    if (_spreading > 0) {
      _afterwards = () => _step(from, to);
      return;
    }
    if (from.isEmpty) return;
    _mixing = null;
    to.add((things: things, paper: paper));
    final state = from.removeLast();
    // What was done to every page is undone on every page.
    final undone = identical(from, _undo);
    final step = _steps[undone ? things : state.things];
    if (step != null) unawaited((undone ? step.undo : step.redo)().onError((_, _) {}));
    things = state.things;
    paper = state.paper;
    chosen = {};
    _offer(switch ((undone, step?.wide ?? false)) {
      (true, true) => tr('Undone, on the other pages too.'),
      (true, false) => tr('Undone.'),
      (false, true) => tr('Redone, on the other pages too.'),
      (false, false) => tr('Redone.'),
    }, redo: undone);
    _changed();
  }

  void _changed() {
    if (chosen.isNotEmpty) {
      chosen = {
        for (final thing in things)
          if (chosen.contains(thing.id)) thing.id,
      };
    }
    _recallsFollow();
    _mapStickers();
    _later();
    notifyListeners();
  }

  // ---- what brings the page back (`recall.dart`)

  /// Reminders that went with the things they were about. With one of these they're back, as
  /// long as the page is open.
  final Map<String, Recall> _asleep = {};

  void _recallsFollow() {
    if (_asleep.isEmpty && shelf.recalls.isEmpty || cover != null) return;
    final about = [
      for (final one in shelf.recalls.values)
        if (one.page == _page && one.things.isNotEmpty) one,
    ];
    if (about.isEmpty && _asleep.isEmpty) return;
    final here = {for (final thing in things) thing.id};
    for (final one in about) {
      if (one.things.any(here.contains)) continue;
      _asleep[one.id] = one;
      shelf.recalls.remove(one.id);
    }
    for (final one in [..._asleep.values]) {
      if (!one.things.any(here.contains)) continue;
      _asleep.remove(one.id);
      shelf.recalls[one.id] = one;
    }
  }

  /// A page of a journal can come back. That of a planner has bells of its own.
  bool get canRecall => cover == null && day == null;

  List<Recall> get recallsHere {
    if (!canRecall) return const [];
    final now = DateTime.now();
    return [
      for (final one in shelf.recallsOn(shelf.page))
        if (one.waiting(now) != null || one.nextAfter(now) != null) one,
    ];
  }

  /// That of what's chosen; null when it has none.
  Recall? get recallNow => chosen.isEmpty
      ? null
      : recallsHere.where((one) => one.things.any(chosen.contains)).firstOrNull;

  /// [one] is set, or as it is from now on. With a [look] that's put on the page for it; what
  /// shows the day already shows the new one.
  Future<void> recall(Recall one, String said, {RecallLook? look}) async {
    if (look != null) {
      final thing = recallSticker(look, one.day, _middle, turn: _tilt * 0.5);
      _add(thing);
      one = one.but(things: [thing.id]);
    }
    final Undo undo;
    try {
      undo = await shelf.recall(one);
    } on Object catch (error) {
      debugPrint('journal: not reminded: $error');
      if (look != null) this.undo();
      return tell(notKept);
    }
    if (_closed) return;
    final dated = <String, Thing>{
      for (final thing in things)
        if (one.things.contains(thing.id))
          if (thing case Sticker(:final picture))
            if (RecallLook.of(picture) case (final look, _) when look.on(one.day) != picture)
              thing.id: thing.pictured(look.on(one.day)),
    };
    if (dated.isNotEmpty) {
      _remember();
      _replace(dated);
      _steps[things] = (undo: undo, redo: () => shelf.recall(one).then((_) {}), wide: false);
      _changed();
    }
    // What was put on the page goes off it again, and the reminder with it.
    if (dated.isNotEmpty || look != null) {
      _offer(said);
      return notifyListeners();
    }
    _offerBack(said, undo);
  }

  /// It doesn't come back.
  Future<void> noRecall(Recall one) async {
    try {
      _offerBack(tr('This page doesn’t come back.'), await shelf.forgetRecall(one.id));
    } on Object catch (error) {
      debugPrint('journal: still reminded: $error');
      tell(notKept);
    }
  }

  /// The way back of something that isn't on the page.
  VoidCallback? _ownWay;
  void _offerBack(String text, Undo undo) {
    if (_closed) return;
    _offer(text);
    _ownWay = () {
      _ownWay = null;
      message = null;
      unawaited(undo().then((_) => _closed ? null : tell(tr('Undone.')), onError: (_) {}));
    };
    notifyListeners();
  }

  // ---- a page of a planner

  /// The day it's for; null for any other page.
  DateTime? get day =>
      cover != null || !shelf.isPlanner(shelf.current) ? null : planIn(shelf.page)?.$2;

  /// What belongs to the planner and is chosen.
  List<Thing> get planned => day == null
      ? const []
      : [
          for (final thing in chosenThings)
            if (isPlanned(thing.id)) thing,
        ];

  /// All that [words] stand for.
  String saidBy(Words words) => switch (day) {
    final day? when isWritten(words.id) =>
      PlanPage.entryOf(words.id, shelf.plans, shelf.current.id, day)?.text ?? words.text,
    _ => words.text,
  };

  /// It's set out otherwise than the other pages.
  bool get isOwn => day != null && (PlanPage.isOwn(things, paper) || _ownFaces(things).isNotEmpty);

  /// The moods, habits and boxes among [some] that look otherwise on this page than on the others.
  Set<Faced> _ownFaces(Iterable<Thing> some) => {
    for (final faced in {for (final one in some) ...facesOf(one)})
      if (shelf.plans.ownFace(faced, shelf.current.id, day!) != null) faced,
  };

  /// The moods that are chosen, the habits or what boxes are made of, when nothing else is.
  Set<Faced> get faced {
    if (day == null) return const {};
    final all = [for (final one in chosenThings) facesOf(one)];
    if (all.any((one) => one.isEmpty)) return const {};
    final names = {for (final one in all) ...one};
    return {for (final one in names) faceKind(one)}.length == 1 ? names : const {};
  }

  /// A picture that someone chose for a box: it has no colour or shape of its own here.
  bool _isPicture(Thing one) =>
      isOfBox(one.id) &&
      switch (one) {
        Sticker() => true,
        Ink() => roleOf(one.id) == emptyBox || !PlanPage.isSign(one),
        _ => false,
      };

  /// The tasks whose boxes are chosen, each once; none when there's a box among them that nothing
  /// is written behind.
  List<PlanEntry> get boxedTasks {
    final all = <String, PlanEntry>{};
    for (final one in chosenThings) {
      if (!isOfBox(one.id)) continue;
      final task = PlanPage.taskAt(one.id, shelf.plans, shelf.current.id, day!);
      if (task == null) return const [];
      all[task.id] = task;
    }
    return [...all.values];
  }

  /// Boxes are chosen that can still be coloured one by one, and have a picture instead.
  bool get boxed => faced.contains(emptyBox) && !chosenThings.every(_isPicture);

  /// One of the boxes that are chosen is ticked off.
  bool get onTicked => boxedTasks.any((one) => one.done);

  /// How a mood, a habit or a box looks on this page.
  Face faceOf(Faced faced) =>
      shelf.plans.ownFace(faced, shelf.current.id, day!) ??
      shelf.plans.faceOf(shelf.current.id, faced);

  /// The same of what's chosen: the box of a task can be another than the rest.
  Face faceNow(Faced faced) =>
      (ofBoxes.contains(faced) ? boxedTasks.firstOrNull?.boxes[faced] : null) ?? faceOf(faced);

  /// Puts [changes] of how things look in the planner; only this page shows them.
  Future<void> changeHere(Map<String, Map<String, Object?>?> changes) {
    final on = day!;
    return _everywhere(() => shelf.changeOn(shelf.current, on, changes), wide: false);
  }

  /// By what's on the page since: what was done to all pages of the planner then, back and
  /// again.
  final _steps = Expando<({Undo undo, Undo redo, bool wide})>();

  /// How many of those are being done. They go one after the other, and undo waits for them, or
  /// it would be what came before that's undone.
  int _spreading = 0;
  Future<void> _spread = Future.value();
  VoidCallback? _afterwards;

  /// [wide] if it's to be seen on other pages than the open one.
  Future<void> _everywhere(Future<Undo> Function() work, {String? said, bool wide = true}) async {
    final page = _page;
    final (before, done) = (_spread, Completer<void>());
    _spread = done.future;
    _spreading++;
    try {
      await before;
      if (!_closed && page == _page) await _doEverywhere(work, said, wide);
    } finally {
      _spreading--;
      done.complete();
    }
    if (_spreading > 0) return;
    final next = _afterwards;
    _afterwards = null;
    if (!_closed && page == _page) next?.call();
  }

  Future<void> _doEverywhere(Future<Undo> Function() work, String? said, bool wide) async {
    if (!await save() || _closed) return;
    final page = _page;
    final Undo undo;
    try {
      undo = await work();
    } on Object catch (error) {
      debugPrint('journal: not on all pages: $error');
      if (!_closed) tell(notKept);
      return;
    }
    final leaf = await shelf.read(page);
    if (_closed || page != _page) return;
    _remember();
    things = leaf.things;
    paper = leaf.paper;
    _kept = (things: things, paper: paper);
    _steps[things] = (undo: undo, redo: () => work().then((_) {}), wide: wide);
    _changed();
    // A box can be something else now, or have its tick beside it again: what's at hand is for that.
    if (!selecting && faced.contains(emptyBox)) {
      choose(chosenThings);
      _lend();
    }
    if (said != null) _offer(said);
    notifyListeners();
  }

  /// All of what's chosen look like that on every page.
  Future<void> alikeEverywhere() {
    final (some, on) = (planned, day!);
    return _everywhere(
      () => shelf.styleAll(shelf.current, on, some),
      said: tr('They all look like this now, on every page.'),
    );
  }

  /// The pages after this one are set out like it.
  Future<void> arrangeNext() {
    final on = day!;
    return _everywhere(
      () => shelf.arrangeLike(shelf.current, on),
      said: tr('The pages from here on are set out like this one.'),
    );
  }

  /// What's chosen, or the whole page, as the planner has it.
  Future<void> plainAgain({bool all = false}) async {
    final (page, on) = (_page, day!);
    ({Undo undo, Undo redo, bool wide})? faces;
    final own = {
      for (final faced in _ownFaces(all ? things : planned))
        if (Plans.faceChange(shelf.current.id, faced, null, on) case (final name, final data))
          name: data,
      // What someone picked for a task belongs to that, as its words do: it only goes with its box.
      if (!all)
        for (final one in boxedTasks)
          if (one.boxes.isNotEmpty) 'entry ${one.id}': one.but(boxes: const {}).toJson(),
    };
    if (own.isNotEmpty) {
      await _everywhere(
        () => shelf.changeOn(shelf.current, on, own),
        said: tr('It’s as in the planner again.'),
        wide: false,
      );
      if (_closed || page != _page) return;
      faces = _steps[things];
    }
    final leaf = Leaf(paper: paper, things: things);
    final out = await shelf.setOut(shelf.current, on, leaf);
    if (_closed || page != _page || !identical(things, leaf.things)) return;
    final now = all
        ? out.bare(leaf)
        : switch (out.plain(leaf, [for (final one in planned) one.id])) {
            final plain when plain.isEmpty => null,
            final plain => Leaf(
              paper: paper,
              things: [for (final one in things) plain[one.id] ?? one],
            ),
          };
    if (now == null) return;
    // One tap is one step, also when the moods and habits were put back first.
    if (faces == null) _remember();
    things = now.things;
    paper = now.paper;
    if (faces != null) _steps[things] = faces;
    _offer(
      all ? tr('This page has the planner style again.') : tr('It’s as in the planner again.'),
    );
    _changed();
  }

  void usePaper(Paper paper) {
    _remember();
    this.paper = paper;
    _changed();
  }

  // ---- pictures of stickers

  final Map<String, ui.Image> _pictures = {};
  final Map<String, Future<void>> _reading = {};

  /// Those that aren't on this phone yet.
  final Set<String> _missing = {};

  /// The pictures on this page that come from a file.
  Set<String> get _files => {
    ...picturesOn(Leaf(paper: paper, things: things)),
    ?cover?.cover.photo,
    ?cover?.cover.sticker,
  }.where((id) => !id.contains('/')).toSet();
  Set<String> get _needed => _files.where((id) => !_pictures.containsKey(id)).toSet();

  /// Where stickers are empty, from a small copy: a finger isn't more exact than that.
  final Map<String, ({ByteData bytes, int width, int height})> _seeThrough = {};

  ui.Image? picture(String id) {
    if (_pictures[id] case final picture?) return picture;
    if (motifPicture(id) case final picture?) {
      _pictures[id] = picture;
      _mapStickers();
      return picture;
    }
    if (!_missing.contains(id)) _reading[id] ??= _readPicture(id);
    return null;
  }

  /// The same in small, for lists: there can be hundreds in them.
  ui.Image? small(String id) => _pictures[id] ?? smalls(id);

  /// Rings when some of those came: enough for a list to paint itself again.
  late final SmallPictures smalls = SmallPictures(_file, drawn: motifPicture);

  /// The same for the covers of books, which are larger.
  late final SmallPictures covers = SmallPictures(
    _file,
    drawn: motifPicture,
    longest: 512,
    most: 60,
  );

  Future<Uint8List?> _file(String id) async {
    if (!shelf.has(id)) await shelf.onMissing?.call(id);
    return shelf.has(id) ? shelf.stickerFile(id).readAsBytes() : null;
  }

  /// The longest side of a picture, in dots. As sharp as a page can show it, but all those of a
  /// page have to be in memory at once, with four bytes for each dot.
  int get _longest => math.sqrt(16e6 / math.max(1, _files.length)).clamp(240.0, 1400.0).round();

  /// Those of other pages: in a while they'd fill the memory of the phone.
  void _forgetPictures() {
    final here = _files;
    _missing.removeWhere((id) => !here.contains(id));
    _seeThrough.removeWhere((id, _) => !here.contains(id) && !id.contains('/'));
    for (final id in [..._pictures.keys]) {
      if (here.contains(id) || id.contains('/')) continue;
      unawaited(_reading.remove(id));
      _pictures.remove(id)?.dispose();
    }
  }

  Future<void> _readPicture(String id) async {
    try {
      if (!shelf.has(id)) await shelf.onMissing?.call(id);
      if (_closed) return;
      if (!shelf.has(id)) {
        _missing.add(id);
        unawaited(_reading.remove(id));
        return;
      }
      final picture = await _decoded(id, _longest);
      if (_closed) return picture.dispose();
      final before = _pictures[id];
      _pictures[id] = picture;
      before?.dispose();
      drawnAgain++;
      _mapStickers();
      notifyListeners();
      _makeRoom();
    } on Object catch (error) {
      // Its file is gone or broken: the page works without it.
      debugPrint('journal: picture $id can’t be shown: $error');
    }
  }

  /// Those that were read while there were fewer on the page are read once more, smaller.
  void _makeRoom() {
    final most = _longest * 1.6;
    for (final id in _files) {
      if (_pictures[id] case final picture? when math.max(picture.width, picture.height) > most) {
        _reading[id] = _readPicture(id);
        return; // one after the other: this is called again when it's there
      }
    }
  }

  /// Something came from the server: pictures that weren't there may be now.
  void _arrived() {
    if (_closed) return;
    for (final id in [..._missing.where(shelf.has)]) {
      _missing.remove(id);
      _reading[id] = _readPicture(id);
    }
    smalls.lookAgain(shelf.has);
    covers.lookAgain(shelf.has);
  }

  /// The same, once it has been read; null when that can't be done. To keep it, make a copy:
  /// with others on the page it's read anew, smaller.
  Future<ui.Image?> pictureOf(String id) async {
    if (picture(id) case final there?) return there;
    await _reading[id];
    return _pictures[id];
  }

  /// The picture called [id] by itself, sharp however many there are on the page; for whoever
  /// asks to dispose of. Null when it can't be had.
  Future<ui.Image?> sharp(String id, {int longest = 1600}) async {
    try {
      if (motifPicture(id) case final motif?) return motif;
      if (!shelf.has(id)) await shelf.onMissing?.call(id);
      if (!shelf.has(id)) return null;
      return await _decoded(id, longest);
    } on Object catch (error) {
      debugPrint('journal: picture $id can’t be opened: $error');
      return null;
    }
  }

  Future<ui.Image> _decoded(String id, int longest) async =>
      decoded(await shelf.stickerFile(id).readAsBytes(), upTo(longest));

  /// Paper or washi looks otherwise now: everything it's on is painted anew.
  void looksChanged() {
    drawnAgain++;
    notifyListeners();
  }

  /// Stickers whose map is being made.
  final Set<String> _mapping = {};

  void _mapStickers() {
    for (final thing in things) {
      if (thing is! Sticker || _seeThrough.containsKey(thing.picture)) continue;
      if (_pictures[thing.picture] case final picture? when _mapping.add(thing.picture)) {
        unawaited(_mapOf(thing.picture, picture));
      }
    }
  }

  Future<void> _mapOf(String id, ui.Image picture) async {
    final whole = Size(picture.width.toDouble(), picture.height.toDouble());
    final scale = math.min(1.0, 96 / whole.longestSide);
    final (width, height) = (
      math.max(1, (whole.width * scale).round()),
      math.max(1, (whole.height * scale).round()),
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      picture,
      Offset.zero & whole,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final drawn = recorder.endRecording();
    try {
      final little = await drawn.toImage(width, height);
      final bytes = await little.toByteData();
      little.dispose();
      if (bytes != null) _seeThrough[id] = (bytes: bytes, width: width, height: height);
    } finally {
      drawn.dispose();
      _mapping.remove(id);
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
    final near = space == _space && zoomed;
    _space = space;
    _covered = covered;
    if (!near) {
      _lifted = 0;
      return fit(tell: false);
    }
    // Who looks at something closely goes on doing so: what's chosen is only moved out from
    // under the bar, and back again once that's smaller.
    _fits(_free, book.page);
    origin = origin.translate(0, _lifted);
    _lifted = 0;
    if (chosen.isEmpty) return;
    final low = chosenThings.map((one) => toScreen(one.bounds.bottomLeft).dy).reduce(math.max);
    final high = chosenThings.map((one) => toScreen(one.bounds.topLeft).dy).reduce(math.min);
    final up = math.min(low + 12 - _free.bottom, high - _free.top - 12);
    if (up <= 0) return;
    _lifted = up;
    origin = origin.translate(0, -up);
  }

  /// How far the page went up for a higher bar.
  double _lifted = 0;

  EdgeInsets _covered = EdgeInsets.zero;
  Rect get _free => _covered.deflateRect(Offset.zero & (_space ?? Size.zero));

  void fit({bool tell = true}) {
    final space = _free;
    final page = book.page;
    _fits(space, page);
    scale = _fitScale;
    origin = _fitOrigin;
    if (tell) notifyListeners();
  }

  void _fits(Rect space, Size page) {
    _fitScale = math.min((space.width - 12) / page.width, (space.height - 14) / page.height);
    _fitOrigin =
        space.topLeft +
        Offset(
          (space.width - page.width * _fitScale) / 2,
          (space.height - page.height * _fitScale) / 2,
        );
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

  /// More is being chosen to go with what was: once nothing is, or it's joined, the hand is
  /// back.
  bool _adding = false;

  void chooseMore() {
    final adding = !selecting;
    take(null);
    _adding = adding;
  }

  void _added() {
    _adding = false;
    selecting = false;
    _lend();
  }

  @override
  void notifyListeners() {
    if (_cornering && boxes.isEmpty) _cornering = false;
    if (_adding && chosen.isEmpty) _added();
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

  // ---- how it's set: what's chosen says so itself, else it's for the next one

  Tape? get _strip => chosenThings.whereType<Tape>().firstOrNull;
  Stroke? get _strokeNow => chosenThings.whereType<Ink>().firstOrNull?.strokes.first;

  /// The shape that's chosen, or the first of them.
  Frame? get frameNow => chosenThings.whereType<Frame>().firstOrNull;

  /// A strip is chosen: it lies as it lies, so whether it bends isn't asked.
  bool get hasTape => _strip != null;
  String get rollNow => _strip?.roll ?? roll;
  double get widthNow => _strip?.width ?? tapeWidth;
  Nib get nibNow => _strokeNow?.nib ?? nib;
  bool get erasingNow => erasing && _strokeNow == null;
  double get nibSizeNow => _strokeNow?.chosenSize ?? nibSize;
  Color get inkNow => _strokeNow?.color ?? inks[nib]!;
  String get stampNow => switch (_strokeNow?.print?.split(':').first) {
    final print? => print,
    null => stamp,
  };

  /// The strips that are chosen, and those still to come.
  void widenTape(double width) {
    tapeWidth = width;
    final tapes = [
      for (final thing in chosenThings)
        if (thing is Tape && !thing.locked) thing,
    ];
    if (tapes.isEmpty) return notifyListeners();
    _act(() => _replace({for (final tape in tapes) tape.id: tape.widened(width)}));
  }

  /// The strips that are chosen come from [id] then, as far as there's enough of it; and the
  /// next ones do.
  void pickRoll(String id) {
    final tapes = [
      for (final thing in chosenThings)
        if (thing is Tape && !thing.locked) thing,
    ];
    if (tapes.isEmpty) return use(() => roll = id);
    final others = tapes.where((tape) => tape.roll != id);
    final room = left(id);
    if (others.fold<double>(0, (sum, tape) => sum + tape.length) > room) {
      return tell(tr('Only {rest} cm left.', {'rest': room ~/ 10}));
    }
    roll = id;
    if (others.isEmpty) return notifyListeners();
    _act(() => _replace({for (final tape in others) tape.id: tape.from(id)}));
  }

  /// The strip that's chosen, to tell one from the next.
  String? get stripId => _strip?.id;

  /// What's on the stamps that are chosen, and on the next one.
  void pickStamp(String id) {
    final stamps = [
      for (final thing in chosenThings)
        if (thing is Ink && !thing.locked && thing.strokes.any((one) => one.nib == Nib.stamp))
          thing,
    ];
    if (stamps.isEmpty) {
      return use(() {
        nib = Nib.stamp;
        stamp = id;
      });
    }
    stamp = id;
    _act(
      () => _replace({
        for (final ink in stamps)
          ink.id: ink.keeping([
            for (final stroke in ink.strokes)
              stroke.nib == Nib.stamp ? stroke.printed(stampPrint) : stroke,
          ]),
      }),
    );
  }

  /// The drawings that are chosen, and what's drawn next.
  void widenInk(double size) {
    nibSize = size;
    final all = [
      for (final thing in chosenThings)
        if (thing is Ink && !thing.locked) thing,
    ];
    if (all.isEmpty) return notifyListeners();
    _act(() => _replace({for (final ink in all) ink.id: ink.widened(size)}));
  }

  String roll = allRolls.first.id;
  double tapeWidth = 15;
  bool bendy = false;

  /// How the next strips are cut, and which end is being chosen for: null is both.
  (TapeEnd, TapeEnd) tapeEnds = tornEnds;
  int? endAt;

  /// The strip that's chosen, else the next ones.
  (TapeEnd, TapeEnd) get endsNow => _strip?.ends ?? tapeEnds;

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

  /// The line around the next shapes, and how wide it is; none for only the fill.
  Color? frameEdge;
  double frameWide = Frame.thinLine;
  double frameCorner = Frame.softCorner;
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
      _adding = false;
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

  String? _offered;
  bool _redoes = false;

  /// What was on the page then: with anything else on it, it's about something older.
  List<Thing>? _offeredFor;

  /// Told apart when the same is said twice: undone, and undone once more.
  int told = 0;

  /// What was just done, with the way back beside it: nobody has to wonder what a tap did.
  void _offer(String text, {bool redo = false}) {
    message = _offered = text;
    _ownWay = null;
    _redoes = redo;
    _offeredFor = things;
    told++;
  }

  /// The way back from what [message] says; null when it isn't about something that was done.
  ({String label, VoidCallback act})? get wayBack =>
      message == null || message != _offered || !identical(_offeredFor, things)
      ? null
      : _ownWay != null
      ? (label: tr('Undo'), act: _ownWay!)
      : _redoes
      ? (canRedo ? (label: tr('Redo'), act: redo) : null)
      : canUndo
      ? (label: tr('Undo'), act: undo)
      : null;

  void tell(String text) {
    message = text;
    notifyListeners();
  }

  double left(String roll) =>
      shelf.left(roll, open: ready ? _tapeNow : shelf.tapeOn(_open), pro: pro, on: _open);

  /// How much of each roll is on the page. Lists ask it for every roll they show.
  Map<String, double> get _tapeNow {
    if (_tape case (final all, final tape)? when identical(all, things)) return tape;
    final tape = Leaf(things: things).tape;
    _tape = (things, tape);
    return tape;
  }

  (List<Thing>, Map<String, double>)? _tape;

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
    _ when cornering => const [],
    null => switch (chosenBounds) {
      null => const [],
      final box => [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft],
    },
    Tape(:final line) => [line.first, line.last],
    final Thing thing => thing.corners,
  };

  /// How far the handles of the sides are from the box, on the screen: with a single row of
  /// words they'd be on top of those of the corners.
  static const _aside = 15.0;

  /// Where words or a shape are taken by to make them wider, narrower, higher or lower: in the
  /// middle of each side, clockwise from the top. The words stay as large, and run on in their
  /// rows. A photo or a sticker would only be pulled out of shape.
  List<Offset> get sides {
    if (cornering) return const [];
    if (single
        case Words(:final pose, :final size, locked: false) ||
            Frame(:final pose, :final size, locked: false)) {
      final off = _aside / (scale * pose.scale);
      final (w, h) = (size.width / 2 + off, size.height / 2 + off);
      return [
        for (final (x, y) in [(0.0, -h), (w, 0.0), (0.0, h), (-w, 0.0)]) pose.outside(Offset(x, y)),
      ];
    }
    return const [];
  }

  /// A side is being pulled: the box is what's looked at.
  bool get stretching => _marked && _doing == _Doing.side;

  /// They know by now that it can be done.
  bool stretched = false;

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

  void remove() {
    final slept = _asleep.length;
    _act(() {
      things = [...things.where((one) => !chosen.contains(one.id))];
      unawaited(HapticFeedback.lightImpact());
    });
    _offer(
      _asleep.length > slept
          ? tr('Taken off the page, and its reminder with it.')
          : tr('Taken off the page.'),
    );
    notifyListeners();
  }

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
    if (_adding && group != null) _added();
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
                flow: () => null,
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

  /// [photo] gets a hole for each of [cuts], and what was in them lies on top, a little aside:
  /// it has come off.
  void cutPhoto(Photo photo, List<Cut> cuts) {
    // It can have been taken away in the meantime, by an undo.
    if (!things.any((one) => one.id == photo.id)) return;
    var rest = photo;
    final pieces = <Photo>[];
    for (final cut in cuts) {
      if (!hasSome(rest, cut)) continue;
      final (:left, :piece) = cutApart(rest, cut, id: freshId());
      rest = left;
      pieces.add(piece);
    }
    if (pieces.isEmpty) return;
    _remember();
    message = null;
    _replace({photo.id: rest});
    things = [...things, ...pieces.map(_comeOff)];
    chosen = {for (final piece in pieces) piece.id};
    tool = Tool.stickers;
    _changed();
  }

  /// So far that the hole shows, but not off the page.
  Thing _comeOff(Photo piece) {
    final (at, box, page) = (piece.pose.at, piece.bounds, book.page);
    final right = math.min(
      (box.width * 0.22).clamp(4.0, 16.0),
      math.max(0.0, page.width - box.right),
    );
    final up = math.min((box.height * 0.3).clamp(4.0, 14.0), math.max(0.0, box.top));
    return piece.moved(at, at + Offset(right, -up), turn: 0.05);
  }

  /// The photo that's chosen is whole again; what was cut out of it stays on the page.
  void closeHoles() {
    if (single case final Photo photo when photo.holes.isNotEmpty) {
      _act(() => _replace({photo.id: photo.snipped(holes: const [])}));
    }
  }

  /// The edge of the piece that's chosen; the hole it's from gets the same one.
  void edgePiece(PieceEdge edge) {
    final piece = single;
    if (piece is! Photo) return;
    final cut = piece.piece;
    if (cut == null) return;
    final (:home, :around) = _from(piece, cut);
    Photo same(Photo photo) => photo.snipped(
      holes: [
        for (final hole in photo.holes) sameCut(hole.cut, cut) ? (cut: hole.cut, edge: edge) : hole,
      ],
    );
    _act(
      () => _replace({
        piece.id: piece.snipped(edge: edge),
        for (final one in [?home, ...around]) one.id: same(one),
      }),
    );
  }

  /// The photo that [piece] is from, if it's still on the page, and the larger pieces that miss
  /// it as well. Of several the same photo the topmost that has its hole.
  ({Photo? home, List<Photo> around}) _from(Photo piece, Cut cut) {
    bool cutHere(Photo photo) => photo.holes.any((one) => sameCut(one.cut, cut));
    final kin = things.whereType<Photo>().where(
      (one) => one.id != piece.id && one.picture == piece.picture,
    );
    final photos = kin.where((one) => one.piece == null);
    return (
      home: photos.where(cutHere).lastOrNull ?? photos.lastOrNull,
      around: [...kin.where((one) => one.piece != null && cutHere(one))],
    );
  }

  /// The piece that's chosen goes back into its photo; when that isn't on the page any more
  /// it comes back too, whole.
  void putBack() {
    final piece = single;
    if (piece is! Photo) return;
    final cut = piece.piece;
    if (cut == null) return;
    final (:home, :around) = _from(piece, cut);
    final back = home == null
        ? wholeOf(piece, id: freshId(), most: Size(book.page.width * 0.9, book.page.height * 0.9))
        : null;
    Photo mended(Photo photo) => photo.snipped(
      holes: [
        for (final one in photo.holes)
          if (!sameCut(one.cut, cut)) one,
      ],
    );
    _act(() {
      _replace({
        if (home != null) home.id: mended(home),
        // Something larger that was cut out around it misses it as well.
        for (final one in around) one.id: mended(one),
      });
      things = [
        for (final thing in things)
          if (thing.id != piece.id) thing else ?back,
      ];
      chosen = {(home ?? back!).id};
    });
    unawaited(HapticFeedback.lightImpact());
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
      line: frameEdge,
      wide: frameWide,
      corner: form == FrameForm.box ? frameCorner : Frame.softCorner,
    ),
  );

  /// The fill of what's chosen, and of what comes next.
  void colour(Color color) {
    final frames = chosenThings.whereType<Frame>();
    if (tool == Tool.frames && frames.isNotEmpty) {
      _act(() {
        _replace({for (final frame in frames) frame.id: frame.coloured(filled: () => color)});
      });
    }
    frameColor = color;
    notifyListeners();
  }

  /// What of things of several kinds can be given one colour together.
  Iterable<Thing> get _paintable =>
      // Moods and habits have colours of their own, that tell what was chosen or ticked.
      chosenThings.where(
        (one) =>
            !one.locked &&
            !isFace(one.id) &&
            !_isPicture(one) &&
            (one is Frame || one is Ink || one is Words),
      );
  bool get canPaint => _paintable.isNotEmpty;
  Color? get paintNow => switch (_paintable.firstOrNull) {
    Frame(:final line, :final filled) => line ?? filled,
    Ink(:final strokes) => strokes.first.color,
    Words(:final style) => style.color,
    _ => null,
  };

  /// Everything that's chosen in one colour, whatever it is. What's filled otherwise than its
  /// line stays lighter than that, and what's on something full of it can still be seen.
  void paintAll(Color color) => _act(() {
    final all = [..._paintable];
    bool isFull(Frame one) => one.filled != null && (one.line == null || one.line == one.filled);
    final full = [
      for (final one in all.whereType<Frame>())
        if (isFull(one)) one,
    ];
    Color on(Thing thing) => full.any((one) => one.bounds.contains(thing.bounds.center))
        ? (color.computeLuminance() < 0.4 ? const Color(0xFFFFFFFF) : const Color(0xFF2B211B))
        : color;
    _replace({
      for (final one in all)
        one.id: switch (one) {
          final Frame frame => frame.coloured(
            line: () => frame.line == null ? null : color,
            filled: () => frame.filled == null
                ? null
                : isFull(frame)
                ? color
                : lighter(color),
          ),
          final Ink ink => ink.keeping([
            for (final stroke in ink.strokes) stroke.coloured(on(ink)),
          ]),
          final Words words => _set(words, style: words.style.copyWith(color: on(words))),
          _ => one,
        },
    });
  });

  /// The second colour for what's chosen and for what comes next; none for one colour.
  void blendTo(Blend? blend) {
    final frames = chosenThings.whereType<Frame>();
    if (frames.isNotEmpty) {
      _act(() {
        _replace({
          for (final frame in frames)
            // Only what's filled can go from one colour to another.
            frame.id: frame.coloured(filled: () => frame.filled ?? frameColor, blend: () => blend),
        });
      });
    }
    frameBlend = blend;
    notifyListeners();
  }

  /// The line around what's chosen and what comes next: its colour, how wide it is, or both.
  void edge({Color? color, double? wide}) {
    final frames = chosenThings.whereType<Frame>();
    if (frames.isNotEmpty) {
      _act(() {
        _replace({
          for (final frame in frames)
            frame.id: frame.coloured(
              line: () => color ?? frame.line ?? frameEdge ?? _edgeOn(frame.filled),
              wide: wide,
            ),
        });
      });
    }
    frameEdge = color ?? frameEdge ?? _edgeOn(frameColor);
    frameWide = wide ?? frameWide;
    notifyListeners();
  }

  /// The boxes that are chosen, when it's nothing but boxes: their corners can be set.
  List<Frame> get boxes =>
      chosen.isNotEmpty && chosenThings.every((one) => one is Frame && one.isBox)
      ? [
          for (final box in chosenThings.cast<Frame>())
            if (!box.locked) box,
        ]
      : const [];

  bool _cornering = false;

  /// Their corners are being set: what they're taken by isn't in the way of them meanwhile.
  bool get cornering => _cornering && boxes.isNotEmpty;
  set cornering(bool value) {
    _cornering = value;
    notifyListeners();
  }

  /// Not at all, a little, more, and as round as can be.
  static const rounds = [0.0, Frame.softCorner, 5.0, Frame.wholeCorner];

  static bool _isSquare(Frame box) => box.corner <= 0.05 || box.square == Frame.allSquare;

  /// Which of [rounds] the box that's chosen has.
  int get roundNow => switch (boxes.firstOrNull) {
    null => 0,
    final box when _isSquare(box) => 0,
    Frame(corner: < 3) => 1,
    Frame(corner: < Frame.wholeCorner) => 2,
    _ => 3,
  };

  void round(int kind) {
    _act(() {
      _replace({
        for (final box in boxes)
          box.id: box.cornered(rounds[kind], kind == 0 || _isSquare(box) ? 0 : box.square),
      });
    });
    frameCorner = rounds[kind];
  }

  /// The corner [at] square when it's round, and round when it's square; clockwise from the
  /// upper left. Of a box without any it's the only one.
  void turnCorner(int at) {
    final off = boxes.firstOrNull?.rounded(at) ?? false;
    _act(() {
      _replace({
        for (final box in boxes)
          box.id: () {
            final (corner, square) = box.corner <= 0.05
                ? (rounds[2], Frame.allSquare)
                : (box.corner, box.square);
            return box.cornered(corner, off ? square | 1 << at : square & ~(1 << at));
          }(),
      });
    });
  }

  /// A line that can be told from what it's around.
  static Color _edgeOn(Color? filled) => filled != null && filled.computeLuminance() < 0.08
      ? const Color(0xFFFFFFFF)
      : const Color(0xFF2B211B);

  /// No line: of one that was only a line, its colour is the fill then.
  void noEdge() {
    final frames = chosenThings.whereType<Frame>();
    if (frames.isNotEmpty) {
      _act(() {
        _replace({
          for (final frame in frames)
            frame.id: frame.coloured(filled: () => frame.filled ?? frame.line, line: () => null),
        });
      });
    }
    frameEdge = null;
    notifyListeners();
  }

  /// Only the line of the chosen frames, or its fill as well.
  void hollow(bool only) => _act(() {
    _replace({
      for (final frame in chosenThings.whereType<Frame>())
        frame.id: only
            ? frame.coloured(line: () => frame.line ?? frame.filled, filled: () => null)
            : frame.coloured(
                line: () => frame.line ?? _edgeOn(frame.filled),
                // The same colour twice would look like no line at all.
                filled: () =>
                    frame.filled ??
                    (frame.line == frameColor
                        ? Color.lerp(frameColor, const Color(0xFFFFFFFF), 0.7)
                        : frameColor),
              ),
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
      _replace({for (final one in words) one.id: _set(one, style: _styled(one, change))});
    });
  }

  /// What was written by hand has its own colours, until someone gives it another one here.
  static WordStyle _styled(Words words, WordStyle Function(WordStyle style) change) {
    final now = change(words.style);
    return words.hand != null && now.color != words.style.color ? now.copyWith(solid: true) : now;
  }

  static Size _sizeOf(Words words, {double? width}) => switch (words.hand) {
    final hand? => handSize(hand, words.style, width: width),
    _ => wordsSize(words.text, words.style, width: width),
  };

  /// [words] with its box made to fit, its top left corner staying where it is.
  /// Its box is never lower than the words are.
  Words _set(Words words, {String? text, WordStyle? style, double? width, double? height}) {
    final fitted = width == null && height == null && words.fitted;
    // Typed over, it isn't handwriting any more.
    final hand = text == null || text == words.text ? words.hand : null;
    var size = hand != null
        ? handSize(hand, style ?? words.style, width: fitted ? null : width ?? words.size.width)
        : wordsSize(
            text ?? words.text,
            style ?? words.style,
            width: fitted ? null : width ?? words.size.width,
            room: book.width - 16,
          );
    // Made higher than its words, it stays that as long as they fit.
    if (!fitted) {
      size = Size(
        size.width,
        math.max(size.height, height ?? (_isHigher(words) ? words.size.height : 0)),
      );
    }
    final corner = Offset(words.size.width - size.width, words.size.height - size.height) / 2;
    return words.changed(
      text: text,
      hand: () => hand,
      style: style,
      size: size,
      fitted: fitted,
      pose: Pose(words.pose.outside(-corner), turn: words.pose.turn, scale: words.pose.scale),
    );
  }

  static bool _isHigher(Words words) =>
      !words.fitted && words.size.height - _sizeOf(words, width: words.size.width).height > 0.5;

  /// [words] with one of its [sides] moved from where it was taken to [point]; the one across
  /// from it stays.
  Words _stretch(Words words, int side, Offset point) {
    final by = words.pose.inside(point) - words.pose.inside(_start);
    final Size(:width, :height) = words.size;
    final most = book.page.longestSide * 1.5 / words.pose.scale;
    // One long word can be broken already; it doesn't have to be made wider for that.
    final least = math.min(
      width,
      words.hand == null ? narrowest(words.text, words.style) : words.style.size * 2,
    );
    final next = switch (side) {
      0 => _set(words, height: math.min(height - by.dy, most)),
      1 => _set(words, width: (width + by.dx).clamp(least, math.max(least, most))),
      2 => _set(words, height: math.min(height + by.dy, most)),
      _ => _set(words, width: (width - by.dx).clamp(least, math.max(least, most))),
    };
    final (dx, dy) = ((next.size.width - width) / 2, (next.size.height - height) / 2);
    return next.changed(
      pose: Pose(
        words.pose.outside(Offset(side == 3 ? -dx : dx, side == 0 ? -dy : dy)),
        turn: words.pose.turn,
        scale: words.pose.scale,
      ),
    );
  }

  /// [frame] with one of its [sides] moved to [point]; the one across from it stays. The side
  /// keeps to the dots of the paper when it's close to them.
  Frame _reshape(Frame frame, int side, Offset point) {
    final Pose(:scale, :turn) = frame.pose;
    final by = frame.pose.inside(point) - frame.pose.inside(_start);
    final Size(:width, :height) = frame.size;
    // Which way is out, and how long it is that way.
    final (across, out) = (side.isOdd, side == 1 || side == 2 ? 1.0 : -1.0);
    final had = across ? width : height;
    var long = had + (across ? by.dx : by.dy) * out;
    if (turn == 0) {
      final middle = across ? frame.pose.at.dx : frame.pose.at.dy;
      final edge = middle + out * (long - had / 2) * scale;
      final dot = (edge / 2.5).round() * 2.5;
      if ((edge - dot).abs() < 0.5) long += (dot - edge) * out / scale;
    }
    final least = math.min(had, 4 / scale);
    long = long.clamp(least, math.max(had, book.page.longestSide * 1.5 / scale));
    final off = out * (long - had) / 2;
    return frame.sized(
      across ? Size(long, height) : Size(width, long),
      Pose(frame.pose.outside(across ? Offset(off, 0) : Offset(0, off)), turn: turn, scale: scale),
    );
  }

  /// How large the shape is while a side of it is being pulled, in millimetres.
  String? get measured => switch (single) {
    Frame(:final size, :final pose) when stretching =>
      '${(size.width * pose.scale).round()} × ${(size.height * pose.scale).round()} mm',
    _ => null,
  };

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
    if (isGathered(words.id)) {
      return tell(tr('This is from another planner: change it there.'));
    }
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
    if (single case final Words words when words.text.trim().isEmpty && words.hand == null) {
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
        // Through a hole it's what lies under it that's touched, and beside a piece as well.
        if (thing is Photo && (thing.piece != null || thing.holes.isNotEmpty)) {
          final open = openIn(thing)?.contains(spot) ?? false;
          if (!open && (pieceShape(thing)?.contains(spot) ?? true)) return true;
          if (near == 0) return false;
          bool beside(Cut cut) => cut.any(
            (loop) =>
                distanceTo([
                  for (final one in [...loop, loop.first]) thing.placeOf(one),
                ], spot) <
                reach,
          );
          return thing.piece == null
              ? thing.holes.any((hole) => beside(hole.cut))
              : beside(thing.piece!);
        }
        if (thing is Frame && thing.drawn != null) {
          final loop = thing.outline!;
          return distanceTo([...loop, loop.first], spot) <
                  reach + math.max(1.5, thing.wide / 2) / thing.pose.scale ||
              thing.filled != null && (Path()..addPolygon(loop, true)).contains(spot);
        }
        // An empty box is taken by its edge, so what's in it can be reached. The small ones of a
        // planner are taken anywhere: what's in those lies over them, and comes first.
        final small = isPlanned(thing.id) && thing.size.shortestSide * thing.pose.scale < 16;
        if (thing is Frame && thing.filled == null && !small) {
          final edge = math.max(3, thing.wide / 2 + 1.5) / thing.pose.scale;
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

  /// The one that's on the page now. The hand that holds it may lie on the page, too.
  int? _pen;

  /// It rubs out: turned around, or with the button on its side held.
  bool _rubs = false;
  bool _button = false;

  /// How flat a pencil was laid down for this line (`Stroke.flat`).
  double _flat = 0;

  /// Where a stylus is above the page, on the screen: its tip is shown before it comes down.
  final ValueNotifier<Offset?> hovering = ValueNotifier(null);

  void hover(Offset? at, {bool button = false}) {
    if (_closed) return;
    _button = button;
    hovering.value = tool == Tool.pens && !looking && !selecting && !busy ? at : null;
  }

  /// How far around its middle the tip reaches, on the page.
  double get reach => erasing || _button ? _rubber : nib.size * nibSize / 2;
  double get _rubber => 1.6 * nibSize + 3 / scale;

  /// The page itself is being moved.
  bool get zooming => _doing == _Doing.sliding || _pinch != null && !_pinchesThings;

  bool get busy => _doing != _Doing.nothing || _pinch != null;

  /// Things that are drawn above the page while they're moved.
  bool get lifting =>
      _marked && (_doing == _Doing.moving || _doing == _Doing.corner || _doing == _Doing.side);

  /// [tilt] and [button] are those of a stylus.
  void down(
    int id,
    Offset at,
    Duration time,
    PointerDeviceKind kind,
    double pressure, {
    double tilt = 0,
    bool button = false,
  }) {
    if (!ready) return;
    hovering.value = null;
    if (kind == PointerDeviceKind.stylus || kind == PointerDeviceKind.invertedStylus) {
      _stylus = true;
      _pen = id;
      _button = button;
      _rubs = kind == PointerDeviceKind.invertedStylus || button;
      if (_fingers.isNotEmpty) {
        _cancel();
        _pinch = null;
        _fingers.clear();
      }
    } else if (_pen != null) {
      return;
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
      _one(id, at, kind, pressure, tilt);
    } else if (_fingers.length == 2) {
      _cancel();
      _beginPinch();
    }
    notifyListeners();
  }

  void _one(int id, Offset screen, PointerDeviceKind kind, double pressure, double tilt) {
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
      final ends = handles;
      final all = [...ends, ...sides];
      final inside = _within(point);
      double far(int index) => (toScreen(all[index]) - screen).distance;
      // The nearest: on something small they're close together.
      final index = all.indexed
          .map((one) => one.$1)
          .fold(0, (near, one) => far(one) < far(near) ? one : near);
      if (all.isNotEmpty && far(index) <= (inside ? 12 : 25)) {
        if (index >= ends.length) {
          _doing = _Doing.side;
          _end = index - ends.length;
        } else if (single is Tape) {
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
        if (erasing || (_rubs && !finger)) {
          _doing = _Doing.erasing;
          _rub(point);
        } else {
          _doing = _Doing.drawing;
          _ruled = false;
          final pen = id == _pen;
          _pressed = pen ? [pressure] : null;
          // Most hold it up to some 50 degrees from upright: that's writing still.
          _flat = pen && nib == Nib.pencil ? ((tilt - 0.95) / 0.45).clamp(0, 1) : 0;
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
    size: nibSize * (1 + 5 * _flat),
    points: _path,
    pressures: _pressed,
    flat: _flat,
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

  void move(int id, Offset at, double pressure, {double tilt = 0, bool button = false}) {
    if (id == _pen &&
        button != _button &&
        (_doing == _Doing.drawing || _doing == _Doing.erasing) &&
        nib != Nib.stamp) {
      // From here on it does the other thing: as if it was lifted and set down again.
      final time = _since;
      up(id, _fingers[id]!, time + const Duration(seconds: 1));
      down(id, at, time, PointerDeviceKind.stylus, pressure, tilt: tilt, button: button);
      return;
    }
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
      case _Doing.drawing when _ruled:
        _along(point);
      case _Doing.drawing:
        if ((point - _path.last).distance < 0.18) return;
        _path = [..._path, point];
        _pressed = _pressed == null ? null : [..._pressed!, pressure];
        drawing = _stroke();
        _hold?.cancel();
        if (nib != Nib.sponge) _hold = Timer(const Duration(milliseconds: 550), _rule);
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
      case _Doing.moving || _Doing.corner || _Doing.side || _Doing.end:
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

  /// The line that's being drawn goes along a ruler.
  bool _ruled = false;

  /// The finger rests at the end of a line that's as good as straight: it's meant to be.
  void _rule() {
    if (_doing != _Doing.drawing || _path.length < 3) return;
    final (from, way) = (_path.first, _path.last - _path.first);
    final long = way.distance;
    if (long < 12 || lengthOf(_path) > long * 1.1) return;
    for (final point in _path) {
      final off = point - from;
      if ((off.dx * way.dy - off.dy * way.dx).abs() / long > long * 0.05) return;
    }
    _ruled = true;
    _along(_path.last);
    unawaited(HapticFeedback.mediumImpact());
    hand.value++;
  }

  /// Straight to [point], and level if that's nearly so.
  void _along(Offset point) {
    final way = point - _start;
    const quarter = math.pi / 2;
    final level = (way.direction / quarter).round() * quarter;
    final to = (way.direction - level).abs() < 0.035
        ? _start + Offset.fromDirection(level, way.distance)
        : point;
    // As many points as if it was drawn by hand: a pencil's grain lies around them.
    final count = math.max(2, (way.distance / 1.2).ceil());
    _path = [for (var i = 0; i <= count; i++) Offset.lerp(_start, to, i / count)!];
    if (_pressed case final pressed?) {
      final even = pressed.reduce((sum, one) => sum + one) / pressed.length;
      _pressed = List.filled(_path.length, even);
    }
    drawing = _stroke();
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
    final near = _rubber;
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
      case _Doing.side:
        if (mine.values.firstOrNull case final Words words) {
          _replace({words.id: _stretch(words, _end, point)});
        } else if (mine.values.firstOrNull case final Frame frame) {
          _replace({frame.id: _reshape(frame, _end, point)});
        }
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
    if (id == _pen) _pen = null;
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
          // Chosen, to be moved and sized; and the next finger doesn't draw one more.
          boxing = false;
          _add(
            Frame(
              id: freshId(),
              pose: Pose(box.center),
              size: box.size,
              line: frameEdge ?? frameColor,
              wide: frameWide,
              corner: frameCorner,
            ),
          );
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
      case _Doing.moving || _Doing.corner || _Doing.side || _Doing.end:
        if (did == _Doing.side && _marked) stretched = true;
        final page = Offset.zero & book.page;
        if (!_marked) {
          // A handle that's only tapped is in the way of what's below it: that's meant then.
          final below = did == _Doing.moving || !(selecting || looking)
              ? null
              : under(_start).firstOrNull;
          if (did == _Doing.moving && !_peeled || below != null && !chosen.contains(below.id)) {
            _touched(_start);
          }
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
        line: frameEdge,
        wide: frameWide,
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

  /// So many lines are in one drawing at most: all of them are written down again for each new
  /// one. After that it goes on in another that belongs to it.
  static const _mostLines = 24;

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
      final under = things.take(things.length - 1);
      if (top.strokes.length < _mostLines) {
        things = [
          ...under,
          Ink.drawn(top.id, [...top.onPage, stroke]).marked(group: () => top.group),
        ];
        _lastInk = (id: top.id, at: now);
      } else {
        final group = top.group ?? freshId();
        final ink = Ink.drawn(freshId(), [stroke]).marked(group: () => group);
        things = [...under, top.group == null ? top.marked(group: () => group) : top, ink];
        _lastInk = (id: ink.id, at: now);
      }
    } else {
      final ink = Ink.drawn(freshId(), [stroke]);
      things = [...things, ink];
      _lastInk = (id: ink.id, at: now);
    }
    _changed();
  }

  void cancelPointer(int id) {
    if (id == _pen) _pen = null;
    // The hand beside a pen: nothing was done with it.
    if (_fingers.remove(id) == null) return;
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
    if (_saving != null) unawaited(save());
    _closed = true;
    shelf.arrived.removeListener(_arrived);
    if (_page.isNotEmpty) shelf.release(_page);
    smalls.dispose();
    covers.dispose();
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
    hand.dispose();
    hovering.dispose();
    super.dispose();
  }
}
