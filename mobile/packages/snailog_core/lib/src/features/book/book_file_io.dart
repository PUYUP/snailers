import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'book_file.dart';

Future<BookFile> openBookFile(String name) async {
  final temporary = await getTemporaryDirectory();
  final folder = Directory('${temporary.path}/books');
  // The one before has long been handed over.
  if (folder.existsSync()) await folder.delete(recursive: true);
  // Each has a folder of its own: one that's stopped late doesn't take the next one with it.
  final own = Directory('${folder.path}/${DateTime.now().microsecondsSinceEpoch}');
  await own.create(recursive: true);
  final file = File('${own.path}/$name');
  return _DiskBookFile(file, file.openWrite());
}

/// On the device's disk: a year of photos is more than a phone's memory should hold.
class _DiskBookFile implements BookFile {
  _DiskBookFile(this._file, this._sink);

  final File _file;
  final IOSink _sink;

  @override
  void add(Uint8List bytes) => _sink.add(bytes);

  @override
  Future<void> settle() => _sink.flush();

  @override
  Future<XFile> finish() async {
    await _sink.close();
    return XFile(_file.path, mimeType: kindOfFile(_file.path));
  }

  @override
  Future<void> discard() async {
    await _sink.close();
    final own = _file.parent;
    if (own.existsSync()) await own.delete(recursive: true);
  }
}
