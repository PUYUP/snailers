import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show ByteData;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart'
    show FileImage, TextDirection, TextPainter, TextSpan, TextStyle;

import '../../ui/packs/motif.dart';
import 'cover.dart' show paintCover;
import 'fonts.dart';
import 'page_painter.dart' show paintPaper;
import 'paint.dart';
import 'plan_page.dart' show forOthers;
import 'recall.dart';
import 'recall_art.dart';
import 'rolls.dart';
import 'shelf.dart';
import 'things.dart';
import 'used.dart' show Swatches, Used;

/// A sticker that comes with the app, as a picture of its own.
ui.Image? motifPicture(String id) => switch (motifStickers[id]) {
  (final Motif motif, final ui.Color ink) => cutOut((canvas) {
    canvas.scale(200 / Motif.size);
    motif.paint(canvas, ink);
  }, const ui.Size(200, 200)),
  null when id.startsWith('emoji/') => _emojiPicture(id.substring('emoji/'.length)),
  null => switch (RecallLook.of(id)) {
    (final look, final day) => recallPicture(look, day),
    null => _shapePicture(id),
  },
};

/// In colour, also those that are a plain sign in the letters of the app.
const _emojis = TextStyle(
  fontSize: 150,
  fontFamily: 'Noto Color Emoji',
  fontFamilyFallback: ['Apple Color Emoji'],
);

/// As this phone draws it: other phones have others.
ui.Image _emojiPicture(String sign) {
  final painter = TextPainter(
    text: TextSpan(text: sign, style: _emojis),
    textDirection: TextDirection.ltr,
  )..layout();
  final scale = 196 / math.max(1, math.max(painter.width, painter.height));
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..translate(100, 100)
    ..scale(scale);
  painter
    ..paint(canvas, ui.Offset(-painter.width / 2, -painter.height / 2))
    ..dispose();
  final picture = recorder.endRecording();
  final image = picture.toImageSync(200, 200);
  picture.dispose();
  return image;
}

ui.Image? _shapePicture(String id) {
  final shape = shapeOf(id);
  if (shape == null) return null;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..translate(100, 100);
  paintShape(canvas, shape.$1, shape.$2, 190);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(200, 200);
  picture.dispose();
  return image;
}

/// The pictures a page needs, by name.
Set<String> picturesOn(Leaf leaf) => {
  ?leaf.paper.picture,
  for (final thing in leaf.things)
    ...switch (thing) {
      Sticker(:final picture) || Photo(:final picture) => [picture],
      Tape(:final roll) => washiOf(roll)?.pictures ?? const <String>[],
      Ink(:final strokes) => [for (final stroke in strokes) ?stroke.ownPrint],
      _ => const <String>[],
    },
};

/// Pages in small, kept as files: so a book of a hundred pages with photos is looked through
/// without having all of them in memory. One is drawn when it's asked for and the page has
/// changed since; one at a time.
class Thumbs {
  Thumbs(this._shelf, this._folder);

  static const _wide = 420.0;

  final Shelf _shelf;
  final Directory _folder;

  Future<void> _busy = Future.value();

  /// The files there are, by their page. One that isn't whole ends with a `_`.
  final Map<String, Set<String>> _here = {};
  static final _named = RegExp(r'^thumb_(.+)_\d+_?\.png$');

  /// The pictures that weren't there when a page was drawn.
  final Map<String, Set<String>> _without = {};

  /// There's a file called [name] in the folder.
  void found(String name) {
    if (_named.firstMatch(name)?[1] case final page?) (_here[page] ??= {}).add(name);
  }

  /// The page called [page] in small; null for one with nothing on it yet, and for one that
  /// isn't [wanted] any more when its turn comes: someone went past it.
  Future<File?> of(String page, BookSize size, {bool Function()? wanted}) async {
    await _shelf.written;
    // One that's there needn't wait for the others that are drawn.
    if (_made(page) case final file?) return file;
    final made = _busy.then((_) => wanted?.call() ?? true ? _of(page, size) : null);
    _busy = made.then((_) {}, onError: (Object _) {});
    return made;
  }

  /// The file with [page] as it is now, if it was drawn. One that misses something will do for
  /// as long as nothing of that has come.
  File? _made(String page) {
    final stamp = _shelf.changedAt(page);
    final files = _here[page];
    if (stamp == null || files == null) return null;
    final name = 'thumb_${page}_$stamp.png';
    if (files.contains(name)) return _file(name);
    final part = 'thumb_${page}_${stamp}_.png';
    final without = _without[page];
    return files.contains(part) && without != null && !without.any(_shelf.has) ? _file(part) : null;
  }

  File _file(String name) => File('${_folder.path}/$name');

  /// The page that's being drawn, for as long as it looks like that.
  String? _drawing;

  Future<File?> _of(String page, BookSize size) async {
    for (var times = 0; times < 3; times++) {
      await _shelf.written;
      if (_made(page) case final file?) return file;
      final stamp = _shelf.changedAt(page);
      if (stamp == null) return null;
      _drawing = page;
      final without = <String>{};
      final (image, :whole) = await draw(page, size, _wide, without: without);
      final ByteData? png;
      try {
        png = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (png == null) return null;
      // Written meanwhile, or its washi changed: once more.
      if (_drawing != page || _shelf.changedAt(page) != stamp) continue;
      forget(page);
      final name = 'thumb_${page}_$stamp${whole ? '' : '_'}.png';
      final fresh = _file('$name.new');
      await fresh.writeAsBytes(png.buffer.asUint8List(), flush: true);
      final file = await fresh.rename(_file(name).path);
      (_here[page] ??= {}).add(name);
      // None, when it's only a font: that's looked for again the next time.
      if (without.isNotEmpty) _without[page] = without;
      return file;
    }
    return null;
  }

  /// [page] as a picture, [wide] dots across; `whole` when nothing on it was missing. To
  /// [print] it its corners aren't round, and what's on a cover has the book [under] it. For
  /// [others] it's without what's only for who made it. With [only] some of what's on it, and
  /// [bare] without the paper: for things that move over the rest.
  Future<(ui.Image, {bool whole})> draw(
    String page,
    BookSize size,
    double wide, {
    bool print = false,
    bool others = false,
    Book? under,
    bool Function(Thing thing)? only,
    bool bare = false,
    Set<String>? without,
  }) => _with(page, wide, without: without, more: [?under?.cover.photo, ?under?.cover.sticker], (
    all,
    pictures,
    whole,
  ) async {
    final leaf = others ? forOthers(all) : all;
    final scale = wide / size.width;
    final image = await paintedInTime(
      wide.round(),
      (size.height * scale).round(),
      inGoes(only == null ? leaf.things : [...leaf.things.where(only)]),
      first: (canvas) {
        if (bare) return;
        canvas.scale(scale);
        // What's on a cover goes over it, whatever that looks like by then.
        if (under != null) {
          paintCover(
            canvas,
            size.page,
            under.cover,
            under.name,
            (id) => pictures[id],
            named: under.showsName,
            flat: true,
          );
        } else if (!page.startsWith(Book.frontMark)) {
          canvas.drawRect(ui.Offset.zero & size.page, _behind);
          paintPaper(canvas, size.page, leaf.paper, (id) => pictures[id], flat: print);
        }
      },
      (canvas, some) {
        canvas
          ..scale(scale)
          ..clipRect(ui.Offset.zero & size.page);
        for (final thing in some) {
          paintThing(canvas, thing, (id) => pictures[id], once: true);
        }
      },
    );
    return (image, whole: whole);
  });

  /// Seen only at the round corners of the paper, which would be black in a photo.
  static final _behind = ui.Paint()..color = const ui.Color(0xFFFFFDF6);

  /// What's on [page], with its pictures read at the size for a page [wide] dots across.
  Future<T> _with<T>(
    String page,
    double wide,
    Future<T> Function(Leaf leaf, Map<String, ui.Image> pictures, bool whole) use, {
    Iterable<String> more = const [],
    Set<String>? without,
  }) async {
    final leaf = await _shelf.read(page);
    return _having(
      {...more, ...picturesOn(leaf)},
      [for (final words in leaf.things.whereType<Words>()) words.style],
      wide * 1.2,
      (pictures, whole) => use(leaf, pictures, whole),
      without: without,
    );
  }

  /// How each of [all] looks, in one picture; `whole` when nothing was missing.
  Future<(ui.Image, {bool whole})> swatches(List<Used> all) => _having(
    Swatches.picturesOf(all),
    [
      for (final one in all)
        if (one.look case Words(:final style)) style,
    ],
    Swatches.side * 1.5,
    (pictures, whole) async {
      final recorder = ui.PictureRecorder();
      Swatches.paint(ui.Canvas(recorder), all, (id) => pictures[id]);
      final drawn = recorder.endRecording();
      final size = Swatches.sizeFor(all.length);
      final image = await drawn.toImage(size.width.round(), math.max(1, size.height.round()));
      drawn.dispose();
      return (image, whole: whole);
    },
  );

  /// How long a picture that's still on the server is waited for.
  static const _patience = Duration(seconds: 12);

  /// [names] of pictures, the longest side at most [longest] dots, and the fonts of [styles].
  /// Those that aren't on this phone are asked for; the ones that don't come are added to
  /// [without].
  Future<T> _having<T>(
    Iterable<String> names,
    Iterable<WordStyle> styles,
    double longest,
    Future<T> Function(Map<String, ui.Image> pictures, bool whole) use, {
    Set<String>? without,
  }) async {
    final pictures = <String, ui.Image>{};
    var whole = true;
    try {
      final files = <String>[];
      for (final id in names) {
        final motif = motifPicture(id);
        motif == null ? files.add(id) : pictures[id] = motif;
      }
      if (_shelf.onMissing case final bring?) {
        await Future.wait([
          for (final id in files)
            if (!_shelf.has(id)) bring(id),
        ]).timeout(_patience, onTimeout: () => const []);
      }
      for (final id in files) {
        if (await _read(id, longest) case final picture?) {
          pictures[id] = picture;
        } else if (!_shelf.stickerFile(id).existsSync()) {
          // On its way from the server: drawn again when it's there.
          whole = false;
          without?.add(id);
        }
      }
      for (final style in styles) {
        // One that isn't on the phone yet doesn't hold up the rest: it's drawn again later.
        whole &= await fetchFont(
          style.font,
          bold: style.bold,
        ).timeout(const Duration(seconds: 3), onTimeout: () => false);
      }
      return await use(pictures, whole);
    } finally {
      for (final picture in pictures.values) {
        picture.dispose();
      }
    }
  }

  Future<ui.Image?> _read(String id, double longest) async {
    try {
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(await _shelf.stickerFile(id).readAsBytes()),
        getTargetSize: (width, height) {
          final scale = longest / math.max(width, height);
          return scale >= 1
              ? const ui.TargetImageSize()
              : ui.TargetImageSize(width: math.max(1, (width * scale).round()));
        },
      );
      final picture = (await codec.getNextFrame()).image;
      codec.dispose();
      return picture;
    } on Object {
      return null;
    }
  }

  /// Draws [page] again the next time, or all of them: what's on them looks otherwise now.
  void forget([String? page]) {
    if (page == null || page == _drawing) _drawing = null;
    final gone = [
      for (final MapEntry(:key, :value) in _here.entries)
        if (page == null || key == page)
          for (final name in value) (key, name),
    ];
    page == null ? _here.clear() : _here.remove(page);
    page == null ? _without.clear() : _without.remove(page);
    for (final (_, name) in gone) {
      unawaited(FileImage(_file(name)).evict());
    }
    if (gone.length <= 8) {
      for (final (_, name) in gone) {
        try {
          _file(name).deleteSync();
        } on FileSystemException {
          // Gone already.
        }
      }
      return;
    }
    // Hundreds of files, when a paper looks otherwise. Those drawn from now on come after it.
    _busy = _busy.then((_) async {
      for (final (page, name) in gone) {
        // Unless it was drawn anew by one that was on its way.
        if (!(_here[page]?.contains(name) ?? false)) await _tryTo(_file(name).delete);
      }
    });
  }

  static Future<void> _tryTo(Future<Object?> Function() work) async {
    try {
      await work();
    } on FileSystemException {
      // Gone already.
    }
  }
}
