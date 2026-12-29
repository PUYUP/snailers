import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;

import 'kept_pictures.dart';

typedef _File = ({int size, DateTime seen});

/// Each picture is a file, the small and the big ones in a folder of their own.
class PictureFiles implements KeptPictures {
  PictureFiles(this._folder, {this.mostSmall = 250 << 20, this.mostBig = 120 << 20});

  final Directory _folder;

  /// In bytes.
  final int mostSmall, mostBig;

  Future<void>? _looked;
  bool _gone = false;
  final _small = <String, _File>{}, _big = <String, _File>{};
  int _smallSize = 0, _bigSize = 0;

  Map<String, _File> _of(String name) => KeptPictures.isSmall(name) ? _small : _big;

  static String _folderOf(String name) => KeptPictures.isSmall(name) ? 'small' : 'big';

  File _file(String name) => File('${_folder.path}/${_folderOf(name)}/$name');

  Future<void> _look() => _looked ??= () async {
    final path = _folder.path;
    try {
      final (small, big) = await Isolate.run(() => (_list('$path/small'), _list('$path/big')));
      // What was put there meanwhile is known better.
      for (final (found, known) in [(small, _small), (big, _big)]) {
        for (final MapEntry(:key, :value) in found.entries) {
          known.putIfAbsent(key, () => value);
        }
      }
      _count();
    } on Object catch (error) {
      debugPrint('pictures: $error');
    }
  }();

  static Map<String, _File> _list(String path) {
    final folder = Directory(path)..createSync(recursive: true);
    final found = <String, _File>{};
    for (final file in folder.listSync().whereType<File>()) {
      if (file.path.endsWith('.next')) {
        file.deleteSync(); // half of one
        continue;
      }
      final about = file.statSync();
      found[file.uri.pathSegments.last] = (size: about.size, seen: about.modified);
    }
    return found;
  }

  void _count() {
    int sum(Map<String, _File> files) => files.values.fold(0, (sum, file) => sum + file.size);
    _smallSize = sum(_small);
    _bigSize = sum(_big);
  }

  @override
  int get size => _smallSize + _bigSize;

  @override
  bool get isFull => _smallSize > mostSmall * 0.85;

  @override
  Future<Set<String>> names() async {
    await _look();
    return {..._small.keys, ..._big.keys};
  }

  @override
  Future<Uint8List?> read(String name) async {
    final file = _file(name);
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException {
      _of(name).remove(name);
      return null;
    }
    unawaited(_seen(name, file, bytes.length));
    return bytes;
  }

  /// So that it's not among the first to go. Once a day is enough.
  Future<void> _seen(String name, File file, int size) async {
    final now = DateTime.now(), before = _of(name)[name];
    if (before != null && now.difference(before.seen) < const Duration(days: 1)) return;
    _of(name)[name] = (size: size, seen: now);
    try {
      await file.setLastModified(now);
    } on FileSystemException catch (error) {
      debugPrint('pictures: $error');
    }
  }

  @override
  Future<void> put(String name, Uint8List bytes) async {
    await _look();
    if (_gone) return;
    try {
      final file = _file(name), next = File('${file.path}.next');
      await next.create(recursive: true);
      await next.writeAsBytes(bytes);
      await next.rename(file.path);
    } on FileSystemException catch (error) {
      // No room left on the phone, say: then it comes from the net again.
      debugPrint('pictures: $error');
      return;
    }
    _of(name)[name] = (size: bytes.length, seen: DateTime.now());
    _count();
    if (_smallSize > mostSmall) await _makeRoom(_small, mostSmall);
    if (_bigSize > mostBig) await _makeRoom(_big, mostBig);
  }

  /// None of them, from now on.
  Future<void> clear() async {
    _gone = true;
    if (_folder.existsSync()) await _folder.delete(recursive: true);
  }

  Future<void> _makeRoom(Map<String, _File> files, int most) async {
    final oldest = files.entries.toList()..sort((a, b) => a.value.seen.compareTo(b.value.seen));
    var size = files.values.fold(0, (sum, file) => sum + file.size);
    final gone = <String>[];
    for (final MapEntry(key: name, value: file) in oldest) {
      if (size < most * 0.8) break;
      size -= file.size;
      gone.add(name);
      files.remove(name);
    }
    _count();
    for (final name in gone) {
      try {
        await _file(name).delete();
      } on FileSystemException catch (error) {
        debugPrint('pictures: $error');
      }
    }
  }
}
