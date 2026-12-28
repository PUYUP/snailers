import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart';

import 'recording.dart' show Seen;
import 'recording_player.dart' show Playable, StillThings;

/// How a page was made as an upright video, to share: the page on a quiet ground, and at the
/// end a moment to look at it as it became.
class Film {
  Film(this.playable, {required this.length, this.logo});

  final Playable playable;
  final Duration length;

  /// Below the page; it isn't there with PRO.
  final ui.Image? logo;

  final _still = StillThings();

  /// 9:16, as phones have it.
  static const size = Size(720, 1280);
  static const rate = 30;
  static const ground = Color(0xFFEFE3D0);

  /// The page at the end, as it became.
  static const _rest = Duration(seconds: 2);

  /// Those to choose from. What was made in a few moments isn't drawn out.
  static List<Duration> lengthsOf(Playable playable) {
    final own = playable.recording.length * 1.5 + _rest;
    return [
      for (final seconds in {
        for (final most in const [15, 30]) math.min(most, (own.inMilliseconds / 1000).ceil()),
      })
        Duration(seconds: seconds),
    ];
  }

  int get frames => length.inSeconds * rate;

  double _progress(double at) {
    final making = length - _rest;
    return math.min(1, at * length.inMicroseconds / making.inMicroseconds);
  }

  /// The page at [at], 0 to 1 of the whole film.
  Seen seen(double at) => playable.recording.at(_progress(at));

  void paint(Canvas canvas, double at) {
    final page = playable.recording.size;
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final room = logo == null
        ? const Rect.fromLTRB(44, 80, 676, 1200)
        : const Rect.fromLTRB(44, 80, 676, 1090);
    final scale = math.min(room.width / page.width, room.height / page.height);
    final paper = Rect.fromCenter(
      center: room.center,
      width: page.width * scale,
      height: page.height * scale,
    );
    canvas
      ..drawRect(
        paper.shift(const Offset(0, 10)),
        Paint()
          ..color = const Color(0x403C2814)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
      )
      ..save()
      ..clipRect(paper)
      ..translate(paper.left, paper.top)
      ..scale(scale);
    final (:things, paper: on) = seen(at);
    _still.paint(canvas, page, on, things, playable.picture);
    canvas.restore();
    if (logo case final logo?) {
      paintImage(
        canvas: canvas,
        rect: const Rect.fromLTWH(210, 1130, 300, 84),
        image: logo,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      );
    }
  }

  Future<Uint8List> _frame(int index) async {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder), index / (frames - 1));
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width.round(), size.height.round());
    picture.dispose();
    final pixels = await image.toByteData();
    image.dispose();
    return pixels!.buffer.asUint8List();
  }

  /// Writes it to [file] as an mp4. [onDone] tells how far it is, 0 to 1; when it answers
  /// false, it stops and there's no file: then this is false too.
  Future<bool> make(File file, {required bool Function(double part) onDone}) async {
    await _channel.invokeMethod<void>('start', {
      'path': file.path,
      'width': size.width.round(),
      'height': size.height.round(),
      'rate': rate,
      'bits': 6000000,
    });
    try {
      Seen? before;
      Future<void> writing = Future.value();
      for (var index = 0; index < frames; index++) {
        if (!onDone(index / frames)) {
          await writing;
          await _channel.invokeMethod<void>('cancel');
          if (file.existsSync()) await file.delete();
          return false;
        }
        final now = seen(index / (frames - 1));
        final same =
            before != null &&
            identical(now.things, before.things) &&
            identical(now.paper, before.paper);
        before = now;
        // The next picture is drawn while the one before is written.
        final pixels = same ? null : await _frame(index);
        await writing;
        writing = pixels == null
            ? _channel.invokeMethod<void>('again')
            : _channel.invokeMethod<void>('frame', {'pixels': pixels});
        // Should it fail while the next one is drawn, that's told when it's waited for.
        unawaited(writing.catchError((Object _) {}));
      }
      await writing;
      await _channel.invokeMethod<void>('finish');
      return true;
    } on Object {
      await _channel.invokeMethod<void>('cancel').catchError((Object _) {});
      rethrow;
    }
  }

  /// The playable is for whoever gave it to let go of.
  void dispose() => _still.dispose();
}

const _channel = MethodChannel('snailog/film');
