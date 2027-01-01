import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show Size;
import 'package:share_plus/share_plus.dart';

import '../book/book_file.dart';
import '../book/book_maker.dart' show PackedPage, packPage;
import '../book/pdf.dart';
import 'shelf.dart';

/// Pages of the digital journal the way a printer wants them: as large as the book is, sharp,
/// and with paper up to the corners.
abstract final class JournalPrint {
  /// 258 dots to the inch, as in the book of what was made on paper.
  static double dotsAcross(BookSize size) => (size.width / 25.4 * 258).roundToDouble();

  static double _points(double millimetres) => millimetres / 25.4 * 72;

  /// Without what a file can't be called.
  static String fileName(String book, String kind, {int? page}) {
    final name = book
        .replaceAll(RegExp(r'[\x00-\x1f/\\:*?"<>|.\s]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final short = String.fromCharCodes(name.runes.take(50));
    return '${['snailog', if (short.isNotEmpty) short, ?page].join('-')}.$kind';
  }

  /// [page] as sharp as it's printed; `whole` when nothing on it was missing.
  static Future<(ui.Image, {bool whole})> picture(Shelf shelf, String page, BookSize size) =>
      shelf.thumbs.draw(page, size, dotsAcross(size), print: true);

  /// A PDF of [pages] of [book], after its cover if that's wanted. [onPage] is told of each as
  /// it begins, by its place in the PDF. Gives the places where something was missing as well:
  /// a sticker still on its way from the server. Null when it was [stopped].
  static Future<(XFile, List<int>)?> pdf(
    Shelf shelf,
    Book book,
    List<String> pages, {
    required bool cover,
    required Future<BookFile> Function(String name) open,
    required void Function(int at) onPage,
    required bool Function() stopped,
  }) async {
    // Drawing one is faster than packing it.
    const atOnce = 3;
    final wide = dotsAcross(book.size);
    final paper = Size(_points(book.size.width), _points(book.size.height));
    final all = [if (cover) book.front, ...pages];
    final missing = <int>[];
    final packing = Queue<Future<PackedPage>>();
    BookFile? file = await open(fileName(book.name, 'pdf'));
    try {
      final to = file;
      final pdf = PicturePdf(to.add, title: book.name);
      Future<void> write() async {
        final page = await packing.removeFirst();
        pdf.addPage(page.jpeg, pixelWidth: page.width, pixelHeight: page.height, paper: paper);
        await to.settle();
      }

      for (final (at, page) in all.indexed) {
        if (stopped()) return null;
        onPage(at);
        // One of a planner that nobody looked at yet is still to be set out.
        if (shelf.stale.contains(page)) await shelf.renew(page);
        final (ui.Image image, :whole) = await shelf.thumbs.draw(
          page,
          book.size,
          wide,
          print: true,
          under: page == book.front ? book : null,
        );
        if (!whole) missing.add(at);
        // Listened to at once: one that fails while others are waited for isn't lost.
        packing.add(packPage(image)..ignore());
        if (packing.length >= atOnce) await write();
      }
      while (packing.isNotEmpty) {
        await write();
      }
      if (stopped()) return null;
      pdf.finish();
      final made = await to.finish();
      file = null;
      return (made, missing);
    } finally {
      await file?.discard();
    }
  }
}
