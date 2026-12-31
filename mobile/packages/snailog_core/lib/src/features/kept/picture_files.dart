import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;

import 'kept_pictures.dart';

typedef _File = ({int size, DateTime seen});

/// Pictures in a folder of their own, that make room for each other.
class _Heap {
  _Heap(this.folder, this.most);

  final Directory folder;

  /// In bytes.
  final int most;
  final files = <String, _File>{};
  int size = 0;

  File file(String name) => File('${folder.path}/$name');

  void count() => size = files.values.fold(0, (sum, file) => sum + file.size);
}

/// Each picture is a file: the small and the big ones of one's own things, and those that were
/// seen elsewhere.
class PictureFiles implements KeptPictures {
  PictureFiles(
    this._folder, {
    int mostSmall = 250 << 20,
    int mostBig = 120 << 20,
    int mostSeen = 60 << 20,
  }) : _small = _Heap(Directory('${_folder.path}/small'), mostSmall),
       _big = _Heap(Directory('${_folder.path}/big'), mostBig),
       _seenSmall = _Heap(Directory('${_folder.path}/seen'), mostSeen),
       _seenBig = _Heap(Directory('${_folder.path}/seenbig'), mostSeen);

  final Directory _folder;
  final _Heap _small, _big, _seenSmall, _seenBig;
  late final _heaps = [_small, _big, _seenSmall, _seenBig];

  Future<void>? _looked;
  bool _gone = false;

  Future<void> _look() => _looked ??= () async {
    final paths = [for (final heap in _heaps) heap.folder.path];
    try {
      final found = await Isolate.run(() => [for (final path in paths) _list(path)]);
      // What was put there meanwhile is known better.
      for (final (at, heap) in _heaps.indexed) {
        for (final MapEntry(:key, :value) in found[at].entries) {
          heap.files.putIfAbsent(key, () => value);
        }
        heap.count();
      }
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

  @override
  int get size => _heaps.fold(0, (sum, heap) => sum + heap.size);

  @override
  bool get isFull => _small.size > _small.most * 0.85;

  @override
  Future<Set<String>> names() async {
    await _look();
    return {..._small.files.keys, ..._big.files.keys};
  }

  @override
  Future<Uint8List?> read(String name) async {
    for (final heap in KeptPictures.isSmall(name) ? [_small, _seenSmall] : [_big, _seenBig]) {
      final file = heap.file(name);
      final Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } on FileSystemException {
        heap.files.remove(name);
        continue;
      }
      unawaited(_seen(heap, name, bytes.length));
      return bytes;
    }
    return null;
  }

  /// So that it's not among the first to go. Once a day is enough.
  Future<void> _seen(_Heap heap, String name, int size) async {
    final now = DateTime.now(), before = heap.files[name];
    if (before != null && now.difference(before.seen) < const Duration(days: 1)) return;
    heap.files[name] = (size: size, seen: now);
    try {
      await heap.file(name).setLastModified(now);
    } on FileSystemException catch (error) {
      debugPrint('pictures: $error');
    }
  }

  @override
  Future<void> put(String name, Uint8List bytes, {bool elsewhere = false}) async {
    await _look();
    if (_gone) return;
    final heap = switch (KeptPictures.isSmall(name)) {
      true => elsewhere ? _seenSmall : _small,
      false => elsewhere ? _seenBig : _big,
    };
    try {
      final file = heap.file(name), next = File('${file.path}.next');
      await next.create(recursive: true);
      await next.writeAsBytes(bytes);
      await next.rename(file.path);
    } on FileSystemException catch (error) {
      // No room left on the phone, say: then it comes from the net again.
      debugPrint('pictures: $error');
      return;
    }
    heap.size += bytes.length - (heap.files[name]?.size ?? 0);
    heap.files[name] = (size: bytes.length, seen: DateTime.now());
    if (heap.size > heap.most) await _makeRoom(heap);
  }

  /// None of them, from now on.
  Future<void> clear() async {
    _gone = true;
    if (_folder.existsSync()) await _folder.delete(recursive: true);
  }

  Future<void> _makeRoom(_Heap heap) async {
    final oldest = heap.files.entries.toList()
      ..sort((a, b) => a.value.seen.compareTo(b.value.seen));
    final gone = <String>[];
    var size = heap.size;
    for (final MapEntry(key: name, value: file) in oldest) {
      if (size < heap.most * 0.8) break;
      size -= file.size;
      gone.add(name);
      heap.files.remove(name);
    }
    heap.count();
    for (final name in gone) {
      try {
        await heap.file(name).delete();
      } on FileSystemException catch (error) {
        debugPrint('pictures: $error');
      }
    }
  }
}
