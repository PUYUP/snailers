import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show FileImage;

import '../../ui/packs/motif.dart';
import 'fonts.dart';
import 'page_painter.dart' show paintPaper;
import 'paint.dart';
import 'rolls.dart';
import 'shelf.dart';
import 'things.dart';

/// A sticker that comes with the app, as a picture of its own.
ui.Image? motifPicture(String id) => switch (motifStickers[id]) {
  (final Motif motif, final ui.Color ink) => cutOut((canvas) {
    canvas.scale(200 / Motif.size);
    motif.paint(canvas, ink);
  }, const ui.Size(200, 200)),
  null => null,
};

/// The pictures a page needs, by name.
Set<String> picturesOn(Leaf leaf) => {
  ?leaf.paper.photo,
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

  /// The page called [page] in small; null for one with nothing on it yet.
  Future<File?> of(String page, BookSize size) async {
    await _shelf.written;
    // One that's there needn't wait for the others that are drawn.
    if (_made(page) case final file? when file.existsSync()) return file;
    final made = _busy.then((_) => _of(page, size));
    _busy = made.then((_) {}, onError: (Object _) {});
    return made;
  }

  /// Where [page] is in small, as it is now; null when it was never written.
  File? _made(String page) => switch (_shelf.changedAt(page)) {
    final stamp? => File('${_folder.path}/thumb_${page}_$stamp.png'),
    null => null,
  };

  Iterable<File> _all() => _folder.existsSync()
      ? _folder.listSync().whereType<File>().where(
          (one) => one.uri.pathSegments.last.startsWith('thumb_'),
        )
      : const [];

  Future<File?> _of(String page, BookSize size) async {
    await _shelf.written;
    final file = _made(page);
    if (file == null || file.existsSync()) return file;
    final (image, :whole) = await draw(page, size, _wide);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (png == null) return null;
    forget(page);
    final fresh = File('${file.path}.new');
    final to = whole ? file.path : file.path.replaceFirst('.png', '_.png');
    await fresh.writeAsBytes(png.buffer.asUint8List(), flush: true);
    return fresh.rename(to);
  }

  /// [page] as a picture, [wide] dots across; `whole` when nothing on it was missing.
  Future<(ui.Image, {bool whole})> draw(String page, BookSize size, double wide) =>
      _with(page, wide, (leaf, pictures, whole) async {
        final scale = wide / size.width;
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)..scale(scale);
        // What's on a cover goes over it, whatever that looks like by then.
        if (!page.startsWith(Book.frontMark)) {
          canvas.drawRect(ui.Offset.zero & size.page, _behind);
          paintPaper(canvas, size.page, leaf.paper, (id) => pictures[id]);
        }
        canvas.clipRect(ui.Offset.zero & size.page);
        for (final thing in leaf.things) {
          paintThing(canvas, thing, (id) => pictures[id]);
        }
        final drawn = recorder.endRecording();
        final image = await drawn.toImage(wide.round(), (size.height * scale).round());
        drawn.dispose();
        return (image, whole: whole);
      });

  /// Seen only at the round corners of the paper, which would be black in a photo.
  static final _behind = ui.Paint()..color = const ui.Color(0xFFFFFDF6);

  static const stagesAcross = 6, stagesDown = 4;

  /// How [page] came about, from bare paper to all that's on it, in one picture: its stages
  /// from the left to the right and then down. A drawing grows line by line.
  Future<ui.Image> stages(String page, BookSize size) {
    final wide = math.min(400, 600 * size.width / size.height).floorToDouble();
    final high = (wide * size.height / size.width).floorToDouble();
    return _with(page, wide, (leaf, pictures, _) async {
      int parts(Thing thing) => thing is Ink ? math.max(1, thing.strokes.length) : 1;
      final all = leaf.things.fold(0, (sum, thing) => sum + parts(thing));
      const count = stagesAcross * stagesDown;
      final sheet = ui.PictureRecorder();
      final together = ui.Canvas(sheet);
      final drawn = <ui.Image>[];
      try {
        for (var stage = 0; stage < count; stage++) {
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder)
            ..scale(wide / size.width)
            ..drawRect(ui.Offset.zero & size.page, _behind);
          paintPaper(canvas, size.page, leaf.paper, (id) => pictures[id]);
          canvas.clipRect(ui.Offset.zero & size.page);
          var left = (all * stage / (count - 1)).ceil();
          for (final thing in leaf.things) {
            if (left <= 0) break;
            final some = thing is Ink && left < thing.strokes.length
                ? thing.keeping(thing.strokes.sublist(0, left))
                : thing;
            paintThing(canvas, some, (id) => pictures[id]);
            left -= parts(thing);
          }
          // Each by itself: all of a full page at once is too much for the graphics chip.
          final image = await _imageOf(recorder.endRecording(), wide, high);
          drawn.add(image);
          together.drawImage(
            image,
            ui.Offset(stage % stagesAcross * wide, stage ~/ stagesAcross * high),
            ui.Paint(),
          );
        }
        return await _imageOf(sheet.endRecording(), wide * stagesAcross, high * stagesDown);
      } finally {
        for (final image in drawn) {
          image.dispose();
        }
      }
    });
  }

  Future<ui.Image> _imageOf(ui.Picture picture, double wide, double high) async {
    final image = await picture.toImage(wide.round(), high.round());
    picture.dispose();
    return image;
  }

  /// What's on [page], with its pictures read at the size for a page [wide] dots across.
  Future<T> _with<T>(
    String page,
    double wide,
    Future<T> Function(Leaf leaf, Map<String, ui.Image> pictures, bool whole) use,
  ) async {
    final leaf = await _shelf.read(page);
    final pictures = <String, ui.Image>{};
    var whole = true;
    try {
      for (final id in picturesOn(leaf)) {
        final picture = motifPicture(id) ?? await _read(id, wide * 1.2);
        if (picture != null) pictures[id] = picture;
        // On its way from the server: drawn again when it's there.
        whole &= picture != null || _shelf.stickerFile(id).existsSync();
      }
      for (final words in leaf.things.whereType<Words>()) {
        // One that isn't on the phone yet doesn't hold up the rest: it's drawn again later.
        whole &= await fetchFont(
          words.style.font,
          bold: words.style.bold,
        ).timeout(const Duration(seconds: 3), onTimeout: () => false);
      }
      return await use(leaf, pictures, whole);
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
    for (final one in _all()) {
      if (page != null && !one.uri.pathSegments.last.startsWith('thumb_${page}_')) continue;
      unawaited(FileImage(one).evict());
      try {
        one.deleteSync();
      } on FileSystemException {
        // Gone already.
      }
    }
  }
}
