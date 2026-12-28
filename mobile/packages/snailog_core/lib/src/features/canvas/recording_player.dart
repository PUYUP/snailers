import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_api/api_v1.dart' show JournalClient, PictureFile;
import 'package:snailog_api/api_v1.dart' as api show Recording;

import 'fonts.dart';
import 'page_painter.dart' show paintPaper;
import 'paint.dart';
import 'recording.dart';
import 'rolls.dart' show othersWashi;
import 'shelf.dart';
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
    return _of(Recording.of(pieces.values), (name) => _fromServer(addresses[name]));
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
    return _of(Recording.of(pieces.values), (name) {
      final file = shelf.stickerFile(name);
      return file.existsSync() ? _read(FileImage(file)) : _fromServer(addresses[name]);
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
    Future<ui.Image?> Function(String name) read,
  ) async {
    if (recording == null) return null;
    othersWashi.addAll(recording.washi);
    othersPapers.addAll(recording.papers);
    final pictures = <String, ui.Image>{};
    await Future.wait([
      for (final name in recording.pictures)
        if (!name.contains('/')) // those come with the app
          read(name).then((picture) {
            if (picture != null) pictures[name] = picture;
          }),
      for (final (font, bold) in recording.fonts)
        fetchFont(font, bold: bold).timeout(const Duration(seconds: 6), onTimeout: () => false),
    ]);
    return Playable(recording, pictures);
  }

  static Future<ui.Image?> _fromServer(PictureFile? file) =>
      file == null ? Future.value() : _read(NetworkImage(file.url));

  static Future<ui.Image?> _read(ImageProvider picture) {
    final done = Completer<ui.Image?>();
    final stream = ResizeImage(
      picture,
      width: 1000,
      height: 1000,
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
    _playable?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_playable) {
    null => const Center(child: CircularProgressIndicator()),
    final playable => RepaintBoundary(
      child: CustomPaint(
        painter: _RecordingPainter(playable, widget.time, over: widget.over),
        size: Size.infinite,
      ),
    ),
  };
}

class _RecordingPainter extends CustomPainter {
  _RecordingPainter(this.playable, this.time, {required this.over}) : super(repaint: time);

  final Playable playable;
  final Animation<double> time;
  final bool over;

  @override
  void paint(Canvas canvas, Size size) {
    if (over && time.value >= 1) return;
    final Recording(size: page, :at) = playable.recording;
    final (:things, :paper) = at(time.value);
    canvas
      ..clipRect(Offset.zero & size)
      ..scale(size.width / page.width, size.height / page.height)
      ..drawRect(Offset.zero & page, Paint()..color = const Color(0xFFFFFDF6));
    paintPaper(canvas, page, paper, playable.picture);
    for (final thing in things) {
      paintThing(canvas, thing, playable.picture);
    }
  }

  @override
  bool shouldRepaint(_RecordingPainter old) => old.playable != playable;
}
