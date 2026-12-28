import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_api/api_v1.dart' show StickerEnumValue;
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/canvas/thumbs.dart' show motifPicture;
import 'package:snailog_core/src/features/canvas/used.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/ui/packs/motif.dart';
import 'package:snailog_core/src/ui/packs/pack.dart';
import 'package:snailog_core/src/ui/stickers.dart';

/// Draws for the web what the app draws itself, so that a page on snailog.com looks like the
/// one in the app: the washi and paper of the packs, their stickers and the reactions, into
/// site/static/looks/; and what they're called and coloured, into the backend. Run it again
/// after a change to any of those: `make web-looks`.
void main() {
  final repo = Directory.current.parent.parent.parent.path;
  final looks = Directory('$repo/site/static/looks');

  testWidgets('the looks of the app, for the web', (tester) async {
    await tester.runAsync(() async {
      final icons = File(
        '${File(Platform.resolvedExecutable).parent.parent.parent.path}'
        '/material_fonts/MaterialIcons-Regular.otf',
      );
      await (FontLoader(
        'MaterialIcons',
      )..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
      if (looks.existsSync()) looks.deleteSync(recursive: true);
      looks.createSync(recursive: true);
    });

    Future<void> write(String name, ui.Image image) async {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${looks.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    }

    ui.Image draw(Size size, double scale, void Function(Canvas canvas) paint) {
      final recorder = ui.PictureRecorder();
      paint(Canvas(recorder)..scale(scale));
      return recorder.endRecording().toImageSync(
        (size.width * scale).round(),
        (size.height * scale).round(),
      );
    }

    await tester.runAsync(() async {
      for (final pack in WashiPack.all.where((one) => !one.isEveryday)) {
        const strip = Size(116, 27);
        await write(
          'tape-${pack.id}',
          draw(strip, 2, (canvas) => PackTapePainter(pack.tapes.first).paint(canvas, strip)),
        );
        // Two rows of the motif, which go on and on.
        const tile = Size(68, 108);
        await write(
          'paper-${pack.id}',
          draw(tile, 2, (canvas) {
            canvas.saveLayer(
              Offset.zero & tile,
              Paint()..color = const Color.fromRGBO(0, 0, 0, 0.11),
            );
            for (final at in const [Offset(17, 10), Offset(51, 64)]) {
              canvas
                ..save()
                ..translate(at.dx, at.dy)
                ..rotate(-0.21)
                ..scale(34 / Motif.size)
                ..translate(-Motif.size / 4, 0);
              pack.motif.paint(canvas, pack.ink);
              canvas.restore();
            }
            canvas.restore();
          }),
        );
      }
      for (final id in motifStickers.keys) {
        final picture = motifPicture(id)!;
        final wide = picture.width.toDouble(), high = picture.height.toDouble();
        final to = Size(wide, high) * (96 / (wide > high ? wide : high));
        await write(
          'sticker-${id.startsWith('/') ? 'any$id' : id}'.replaceAll('/', '-'),
          draw(
            to,
            1,
            (canvas) => canvas.drawImageRect(
              picture,
              Rect.fromLTWH(0, 0, wide, high),
              Offset.zero & to,
              Paint()..filterQuality = FilterQuality.high,
            ),
          ),
        );
        picture.dispose();
      }
    });

    final key = GlobalKey();
    for (final sticker in StickerEnumValue.values) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: Padding(padding: const EdgeInsets.all(5), child: MiniSticker(sticker)),
            ),
          ),
        ),
      );
      final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(
        () async => write('stuck-${sticker.value}', await box.toImage(pixelRatio: 3)),
      );
    }

    /// The outline of a shape, a unit long, its middle at 0.
    String outline(FrameForm form) {
      final size = switch (form.size) {
        Size(width: 40, height: 38) => const Size.square(1),
        final size => size / size.longestSide,
      };
      // Larger than it is: outlines are drawn in millimetres.
      const large = 100.0;
      final path = frameOutline(
        form,
        Rect.fromCenter(
          center: Offset.zero,
          width: size.width * large,
          height: size.height * large,
        ),
        0,
      );
      return [
        for (final line in path.computeMetrics())
          'M${[for (var at = 0.0; at < line.length; at += line.length / 160)
            if (line.getTangentForOffset(at)?.position case final spot?) '${(spot.dx / large).toStringAsFixed(3)} ${(spot.dy / large).toStringAsFixed(3)}'].join('L')}Z',
      ].join();
    }

    String hex(Color color) =>
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    Map<String, Map<String, String>> names() => {
      'washi': {for (final roll in allRolls) roll.id: roll.name},
      'sticker': {for (final id in motifStickers.keys) id: usedName(UsedKind.sticker, id)},
      'shape': {for (final form in FrameForm.values) form.name: formLabel(form)},
      'pen': {for (final nib in Nib.values) nib.name: nibLabel(nib)},
      'paper': {for (final ruling in Ruling.values) ruling.name: rulingLabel(ruling)},
    };
    // What those are in the other languages, by the English one; and the units of materials.
    final english = {
      for (final some in names().values) ...some.values,
      ...const ['Handmade', 'Photo', 'Date', 'sheet', 'roll', 'pack', 'piece', 'box'],
    };
    final words = {
      for (final language in AppLanguage.values.skip(1))
        language.code.toLowerCase(): {for (final word in english) word: ?textsOf(language)[word]},
    };
    final data = {
      'papers': {
        for (final pack in WashiPack.all)
          if (!pack.isEveryday) pack.id: hex(pack.paper),
      },
      'shapes': {for (final form in FrameForm.values) form.name: outline(form)},
      'names': names(),
      'words': words,
    };
    File('$repo/backend/apps/feed/looks.json')
        .writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(data)}\n');
  });
}
