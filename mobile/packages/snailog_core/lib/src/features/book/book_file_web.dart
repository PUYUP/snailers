import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import 'book_file.dart';

Future<BookFile> openBookFile(String name) async => _MemoryBookFile(name);

class _MemoryBookFile implements BookFile {
  _MemoryBookFile(this._name);

  final String _name;
  final _bytes = BytesBuilder(copy: false);

  @override
  void add(Uint8List bytes) => _bytes.add(bytes);

  @override
  Future<void> settle() async {}

  @override
  Future<XFile> finish() async =>
      XFile.fromData(_bytes.takeBytes(), mimeType: 'application/pdf', name: _name);

  @override
  Future<void> discard() async => _bytes.clear();
}
