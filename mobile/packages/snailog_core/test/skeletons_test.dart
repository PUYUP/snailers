import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/canvas/paint.dart' show paintThing;
import 'package:snailog_core/src/features/canvas/shelf.dart' show BookSize;
import 'package:snailog_core/src/features/canvas/skeletons.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/i18n/tr.dart';

/// Where to leave pictures, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');
const _ink = Color(0xFF6B5443);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final file in ['Caveat', 'PlusJakartaSans']) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(
        'packages/snailog_core/$file',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
  tearDown(() => appLanguage = AppLanguage.english);

  test('every layout stays on every page, in every language', () {
    for (final language in AppLanguage.values) {
      appLanguage = language;
      for (final size in BookSize.values) {
        final page = Offset.zero & size.page;
        for (final skeleton in Skeleton.values) {
          final things = skeleton.build(size.page, _ink);
          final labels = [
            for (final thing in things)
              if (thing is Frame && thing.filled != null && thing.size.height == 7) thing.bounds,
          ];
          for (final (index, one) in labels.indexed) {
            for (final other in labels.skip(index + 1)) {
              expect(
                one.overlaps(other),
                isFalse,
                reason: '$language ${size.name} ${skeleton.name}: labels on top of each other',
              );
            }
          }
          for (final thing in things) {
            final box = thing.bounds;
            expect(
              page.contains(box.topLeft) && page.inflate(0.5).contains(box.bottomRight),
              isTrue,
              reason: '$language ${size.name} ${skeleton.name}: ${thing.toJson()} at $box',
            );
            expect((thing.locked, thing.printed), (true, true));
          }
        }
      }
    }
  });

  test('to look at', () async {
    if (_shots.isEmpty) return;
    for (final (name, language, size) in [
      ('t1', AppLanguage.indonesian, BookSize.a5),
      ('t2', AppLanguage.german, BookSize.a6),
      ('t3', AppLanguage.polish, BookSize.square),
      ('t4', AppLanguage.french, BookSize.traveler),
    ]) {
      appLanguage = language;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(3);
      const across = 6;
      final all = Skeleton.values.skip(1).toList();
      for (final (index, skeleton) in all.indexed) {
        canvas
          ..save()
          ..translate(
            4 + (index % across) * (size.width + 5),
            4 + (index ~/ across) * (size.height + 5),
          )
          ..drawRect(Offset.zero & size.page, Paint()..color = const Color(0xFFFFFDF6));
        for (final thing in skeleton.build(size.page, _ink)) {
          paintThing(canvas, thing, (_) => null);
        }
        canvas.restore();
      }
      final image = await recorder.endRecording().toImage(
        ((size.width + 5) * across + 4).ceil() * 3,
        ((size.height + 5) * (all.length / across).ceil() + 4).ceil() * 3,
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
