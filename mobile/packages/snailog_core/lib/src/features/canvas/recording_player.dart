import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_api/api_v1.dart' show JournalClient, PictureFile;
import 'package:snailog_api/api_v1.dart' as api show Recording;

import '../sound/replay.dart';
import 'fonts.dart';
import 'page_painter.dart' show paintPaper;
import 'paint.dart';
import 'recording.dart';
import 'rolls.dart' show othersWashi;
import 'shelf.dart';
import 'things.dart';
import 'thumbs.dart' show motifPicture;

/// A recording with all that's needed to paint it.
class Playable {
  Playable(this.recording, this._pictures);

  final Recording recording;
  final Map<String, ui.Image> _pictures;

  ui.Image? picture(String id) {
    if (_pictures[id] case final there?) return there;
    final motif = motifPicture(id);
    if (motif != null) _pictures[id] = motif;
    return motif;
  }

  void dispose() {
    for (final one in _pictures.values) {
      one.dispose();
    }
    _pictures.clear();
  }

  /// How the page at place [at] of a post in the feed was made; null when there's nothing.
  static Future<Playable?> shown(JournalClient server, String item, int at) async {
    final (pieces, addresses) = await _all(
      (after) => server.journalShownRecordingsRetrieve(id: item, at: at, after: after),
    );
    return _of(
      await Recording.read(pieces.values),
      (name, longest) => _fromServer(addresses[name], longest),
    );
  }

  /// How a page of one's own was made: what's on this phone, and from the server what was
  /// done on another.
  static Future<Playable?> own(Shelf shelf, JournalClient? server, String page) async {
    final pieces = <String, List<int>>{
      for (final key in shelf.recordedPieces(page))
        key: await shelf.recordingFile(key).readAsBytes(),
    };
    final addresses = <String, PictureFile>{};
    if (server != null) {
      try {
        final (others, pictures) = await _all(
          (after) => server.journalRecordingsRetrieve(page: page, after: after),
        );
        pieces.addAll(others);
        addresses.addAll(pictures);
      } on Object catch (error) {
        debugPrint('journal: only the recordings of this phone: $error');
      }
    }
    return _of(await Recording.read(pieces.values), (name, longest) {
      final file = shelf.stickerFile(name);
      return file.existsSync()
          ? _read(FileImage(file), longest)
          : _fromServer(addresses[name], longest);
    });
  }

  static Future<(Map<String, List<int>>, Map<String, PictureFile>)> _all(
    Future<api.Recording> Function(String? after) ask,
  ) async {
    final pieces = <String, List<int>>{};
    final pictures = <String, PictureFile>{};
    while (true) {
      final some = await ask(pieces.keys.lastOrNull);
      for (final piece in some.pieces) {
        pieces[piece.key] = base64Decode(piece.data);
      }
      for (final one in some.pictures) {
        pictures[one.name] = one;
      }
      if (!some.more || some.pieces.isEmpty) return (pieces, pictures);
    }
  }

  static Future<Playable?> _of(
    Recording? recording,
    Future<ui.Image?> Function(String name, int longest) read,
  ) async {
    if (recording == null) return null;
    othersWashi.addAll(recording.washi);
    othersPapers.addAll(recording.papers);
    final pictures = <String, ui.Image>{};
    Future<void> get(String name, int longest, {String? as}) async {
      if (await read(name, longest) case final picture?) pictures[as ?? name] = picture;
    }

    final papers = {for (final paper in recording.papers.values) paper.picture: paper.id};
    final others = [
      for (final name in recording.pictures)
        if (!name.contains('/') && !papers.containsKey(name)) name, // those come with the app
    ];
    // All of them have to fit in the memory at once, with four bytes for each dot.
    final each = math.sqrt(12e6 / math.max(1, others.length)).clamp(200.0, 1000.0).round();
    await Future.wait([
      for (final name in others) get(name, each),
      // Paper is as large as the page, and that fills the screen. One's own may have got
      // another picture since then, and is asked for by that name; when the one from then
      // can't be had, that's still better than bare paper.
      for (final MapEntry(key: name, value: id) in papers.entries)
        () async {
          final now = photoPaperOf(id)?.picture ?? name;
          await get(name, 2000, as: now);
          if (!pictures.containsKey(now)) await get(now, 2000);
        }(),
      for (final (font, bold) in recording.fonts)
        fetchFont(font, bold: bold).timeout(const Duration(seconds: 6), onTimeout: () => false),
    ]);
    return Playable(recording, pictures);
  }

  static Future<ui.Image?> _fromServer(PictureFile? file, int longest) =>
      file == null ? Future.value() : _read(NetworkImage(file.url), longest);

  static Future<ui.Image?> _read(ImageProvider picture, int longest) {
    final done = Completer<ui.Image?>();
    final stream = ResizeImage(
      picture,
      width: longest,
      height: longest,
      policy: ResizeImagePolicy.fit,
    ).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void end(ui.Image? image) {
      if (done.isCompleted) {
        image?.dispose();
        return;
      }
      done.complete(image);
      stream.removeListener(listener);
    }

    listener = ImageStreamListener((info, _) {
      end(info.image.clone());
      info.dispose();
    }, onError: (_, _) => end(null));
    stream.addListener(listener);
    return done.future.timeout(const Duration(seconds: 25), onTimeout: () => null);
  }
}

/// Plays how a page was made, at the moment [time] is at.
class RecordingPlayer extends StatefulWidget {
  const RecordingPlayer({
    required this.load,
    required this.time,
    required this.onReady,
    this.onNothing,
    this.over = true,
    super.key,
  });

  final Future<Playable?> Function() load;
  final AnimationController time;

  /// It can begin; this is how long it is.
  final ValueChanged<Duration> onReady;

  /// There's nothing to play, or it can't be had now.
  final ValueChanged<Object?>? onNothing;

  /// It lies over a picture of the page, which is to be seen at the end.
  final bool over;

  @override
  State<RecordingPlayer> createState() => _RecordingPlayerState();
}

class _RecordingPlayerState extends State<RecordingPlayer> {
  Playable? _playable;
  final _still = StillThings();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    // Whatever happens at once is only told once this is built.
    await Future<void>.value();
    Object? wrong;
    Playable? found;
    try {
      found = await widget.load();
    } on Object catch (error) {
      wrong = error;
    }
    if (!mounted) return found?.dispose();
    if (found == null) return widget.onNothing?.call(wrong);
    setState(() => _playable = found);
    widget.onReady(found.recording.length);
  }

  @override
  void dispose() {
    _still.dispose();
    _playable?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_playable) {
    null => const Center(child: CircularProgressIndicator()),
    final playable => RepaintBoundary(
      child: CustomPaint(
        painter: _RecordingPainter(
          playable,
          _still,
          repaint: widget.time,
          // Over the picture of the page, that's what's seen at the end.
          seen: () => widget.over && widget.time.value >= 1
              ? null
              : playable.recording.at(widget.time.value),
        ),
        size: Size.infinite,
      ),
    ),
  };
}

/// A page as it was at the moment its sound is at.
class HeardPage extends StatefulWidget {
  const HeardPage(this.playable, this.replay, {super.key});

  final Playable playable;
  final Replay replay;

  @override
  State<HeardPage> createState() => _HeardPageState();
}

class _HeardPageState extends State<HeardPage> {
  final _still = StillThings();

  @override
  void dispose() {
    _still.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final HeardPage(:playable, :replay) = widget;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _RecordingPainter(
          playable,
          _still,
          repaint: replay.position,
          seen: () => playable.recording.atTime(replay.preciseTime),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _RecordingPainter extends CustomPainter {
  _RecordingPainter(this.playable, this.still, {required this.seen, required super.repaint});

  final Playable playable;
  final StillThings still;

  /// How the page is now; null when there's nothing to paint.
  final Seen? Function() seen;

  @override
  void paint(Canvas canvas, Size size) {
    final now = seen();
    if (now == null) return;
    final page = playable.recording.size;
    final (:things, :paper) = now;
    canvas
      ..clipRect(Offset.zero & size)
      ..scale(size.width / page.width, size.height / page.height);
    still.paint(canvas, page, paper, things, playable.picture);
  }

  @override
  bool shouldRepaint(_RecordingPainter old) => old.playable != playable;
}

/// What lies still at the bottom of a page that's being played, as one picture: a full page
/// drawn anew for every frame is too much for a phone.
class StillThings {
  /// Across, as sharp as the picture of the page that's seen afterwards.
  static const _wide = 1600.0;

  ui.Image? _image;
  List<Thing> _things = const [];
  Paper? _paper;
  List<Thing> _before = const [];

  /// How many are in the picture.
  int get count => _things.length;

  static int _same(List<Thing> a, List<Thing> b) {
    var count = 0;
    while (count < a.length && count < b.length && identical(a[count], b[count])) {
      count++;
    }
    return count;
  }

  void paint(Canvas canvas, Size page, Paper paper, List<Thing> things, Pictures pictures) {
    // Those above one that's moving have to wait: else it's drawn anew all the time.
    final still = _same(_before, things);
    _before = things;
    final stays = identical(paper, _paper) && _same(_things, things) == _things.length;
    if (_image == null || !stays) {
      _keep(page, paper, things.sublist(0, _same(_things, things)), pictures, anew: true);
    }
    if (still - _things.length >= 6) {
      _keep(page, paper, things.sublist(0, still), pictures, anew: false);
    }
    final image = _image!;
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & page,
      Paint()..filterQuality = FilterQuality.medium,
    );
    for (final thing in things.skip(_things.length)) {
      paintThing(canvas, thing, pictures);
    }
  }

  void _keep(Size page, Paper paper, List<Thing> things, Pictures pictures, {required bool anew}) {
    final scale = _wide / page.width;
    final (width, height) = (_wide.round(), (page.height * scale).round());
    final old = _image;
    _image = paintedInGoes(
      width,
      height,
      inGoes(things.skip(anew ? 0 : _things.length)),
      first: (canvas) {
        if (!anew && old != null) canvas.drawImage(old, Offset.zero, Paint());
        if (!anew) return;
        canvas
          ..scale(scale)
          ..drawRect(Offset.zero & page, Paint()..color = const Color(0xFFFFFDF6));
        paintPaper(canvas, page, paper, pictures);
      },
      (canvas, some) {
        canvas.scale(scale);
        for (final thing in some) {
          paintThing(canvas, thing, pictures);
        }
      },
    );
    old?.dispose();
    _things = things;
    _paper = paper;
  }

  void dispose() {
    _image?.dispose();
    _image = null;
    _things = const [];
  }
}
