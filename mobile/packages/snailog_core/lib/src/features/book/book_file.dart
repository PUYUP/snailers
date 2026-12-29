import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import 'book_file_web.dart' if (dart.library.io) 'book_file_io.dart' as device;

/// Where a book is written to while it's made.
abstract interface class BookFile {
  void add(Uint8List bytes);

  /// Waits until what was added is really written.
  Future<void> settle();
  Future<XFile> finish();
  Future<void> discard();
}

Future<BookFile> openBookFile(String name) => device.openBookFile(name);

String kindOfFile(String name) => name.endsWith('.zip') ? 'application/zip' : 'application/pdf';
