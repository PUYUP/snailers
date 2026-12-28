import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'book_file.dart';
import 'book_pages.dart';
import 'pdf.dart';

/// A photo in the book couldn't be read, so it isn't made with a hole in it.
class PhotoMissing implements Exception {
  const PhotoMissing();
}

typedef ShareBook = Future<void> Function(XFile book, String name, Rect? from);

/// Hands the PDF to the phone's own share sheet: saving it, printing it or sending it on. A
/// browser that can't share downloads it.
final shareBookProvider = Provider<ShareBook>(
  (_) =>
      (book, name, from) => SharePlus.instance.share(
        ShareParams(files: [book], fileNameOverrides: [name], sharePositionOrigin: from),
      ),
);

final openBookFileProvider = Provider<Future<BookFile> Function(String name)>((_) => openBookFile);

/// Draws the pages of a book one by one, here on the device, and shows each while it does:
/// what's printed is what was looked at.
class BookMaker extends ConsumerStatefulWidget {
  const BookMaker({
    required this.pages,
    required this.title,
    required this.fileName,
    required this.onPage,
    required this.onDone,
    required this.onFailed,
    super.key,
  });

  final List<BookLeaf> pages;
  final String title;
  final String fileName;
  final ValueChanged<int> onPage;
  final ValueChanged<XFile> onDone;
  final ValueChanged<Object> onFailed;

  @override
  ConsumerState<BookMaker> createState() => _BookMakerState();
}

class _BookMakerState extends ConsumerState<BookMaker> {
  /// Pixels for each of the page's own: 258 to the inch on A5.
  static const _sharpness = 5.0;

  /// Pages being packed at once. The phone draws one faster than it packs one.
  static const _atOnce = 3;

  final _boundary = GlobalKey();
  int _at = 0;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    unawaited(WakelockPlus.enable().catchError((Object _) {}));
    unawaited(_make());
  }

  @override
  void dispose() {
    unawaited(WakelockPlus.disable().catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _make() async {
    BookFile? file;
    final packing = Queue<Future<PackedPage>>();
    try {
      final open = file = await ref.read(openBookFileProvider)(widget.fileName);
      final pdf = PicturePdf(open.add, title: widget.title);
      Future<void> write() async {
        final page = await packing.removeFirst();
        pdf.addPage(page.jpeg, pixelWidth: page.width, pixelHeight: page.height);
        await open.settle();
      }

      for (var page = 0; page < widget.pages.length; page++) {
        if (!mounted) return;
        setState(() => _at = page);
        widget.onPage(page);
        final drawn = await _draw();
        if (drawn == null) return;
        // Listened to at once: one that fails while others are waited for isn't lost.
        packing.add(packPage(drawn)..ignore());
        if (packing.length >= _atOnce) await write();
      }
      while (packing.isNotEmpty) {
        await write();
      }
      if (!mounted) return;
      pdf.finish();
      final book = await open.finish();
      file = null;
      if (mounted) widget.onDone(book);
    } on Object catch (error, trace) {
      debugPrint('Making the book failed: $error\n$trace');
      if (mounted) widget.onFailed(error);
    } finally {
      await file?.discard();
    }
  }

  /// The page that's on the screen, once its photos are there. Null when it's gone.
  Future<ui.Image?> _draw() async {
    for (var attempt = 0; ; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return null;
      if (await _photosThere()) break;
      if (attempt == 2) throw const PhotoMissing();
      await Future<void>.delayed(Duration(seconds: 1 + attempt));
      if (!mounted) return null;
      setState(() => _attempt++); // asks for them again
    }
    if (!mounted) return null;
    // Those that just came are drawn in the next frame.
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
    final context = _boundary.currentContext;
    if (context == null || !context.mounted) return null;
    return (context.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: _sharpness);
  }

  Future<bool> _photosThere() async {
    final photos = <ImageProvider>{};
    void look(Element element) {
      if (element.widget case Image(:final image)) photos.add(image);
      element.visitChildren(look);
    }

    final page = _boundary.currentContext!;
    page.visitChildElements(look);
    var there = true;
    await Future.wait([
      for (final photo in photos)
        precacheImage(
          photo,
          page,
          onError: (_, _) {
            there = false;
            unawaited(photo.evict());
          },
        ),
    ]);
    return there;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    key: _boundary,
    child: BookPageView(widget.pages[_at], key: ValueKey((_at, _attempt))),
  );
}

typedef PackedPage = ({Uint8List jpeg, int width, int height});

/// [page] as a JPEG, made beside the rest of the app. The picture itself is gone then.
Future<PackedPage> packPage(ui.Image page) async {
  final (width, height) = (page.width, page.height);
  try {
    final pixels = (await page.toByteData())!;
    final jpeg = await compute(_encode, (
      pixels: pixels.buffer.asUint8List(),
      width: width,
      height: height,
    ));
    return (jpeg: jpeg, width: width, height: height);
  } finally {
    page.dispose();
  }
}

Uint8List _encode(({Uint8List pixels, int width, int height}) page) => img.encodeJpg(
  img.Image.fromBytes(
    width: page.width,
    height: page.height,
    bytes: page.pixels.buffer,
    bytesOffset: page.pixels.offsetInBytes,
    numChannels: 4,
  ),
  quality: 86,
);
