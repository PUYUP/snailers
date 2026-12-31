import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'outbox_store.dart';
import '../../../core/json.dart';

OutboxStore outboxStore() => FileOutboxStore(() async {
  final support = await getApplicationSupportDirectory();
  return Directory('${support.path}/live_outbox');
});

/// Two files each: the photo first, then what it is, so half a moment is never read.
class FileOutboxStore implements OutboxStore {
  FileOutboxStore(this._folder);

  final Future<Directory> Function() _folder;
  late final Future<Directory> _ready = _folder().then((folder) => folder.create(recursive: true));

  Future<File> _file(String id, String kind) async => File('${(await _ready).path}/$id.$kind');

  @override
  Future<List<PendingMoment>> load() async {
    final moments = <PendingMoment>[];
    final photos = <File>[];
    await for (final file in (await _ready).list()) {
      if (file is! File) continue;
      if (!file.path.endsWith('.json')) {
        photos.add(file);
        continue;
      }
      try {
        moments.add(
          PendingMoment.fromJson(jsonOf(await file.readAsBytes()) as Map<String, Object?>),
        );
      } on Object catch (error) {
        debugPrint('Live outbox: $error');
        await _clear(file);
      }
    }
    final waiting = {for (final moment in moments) moment.id};
    for (final photo in photos) {
      final name = photo.uri.pathSegments.last;
      if (!waiting.contains(name.split('.').first)) await _clear(photo);
    }
    return moments..sort((a, b) => a.at.compareTo(b.at));
  }

  /// Half a moment, left when the phone gave up in the middle of keeping it: nobody can
  /// send it any more. A new one may still be on its way.
  Future<void> _clear(File file) async {
    try {
      final age = DateTime.now().difference(await file.lastModified());
      if (age > const Duration(days: 1)) await file.delete();
    } on FileSystemException {
      // Gone already.
    }
  }

  @override
  Future<void> save(PendingMoment moment, Uint8List? photo) async {
    if (photo != null) await (await _file(moment.id, 'photo')).writeAsBytes(photo, flush: true);
    await (await _file(moment.id, 'json')).writeAsString(jsonEncode(moment.toJson()), flush: true);
  }

  @override
  Future<Uint8List?> photo(PendingMoment moment) async =>
      moment.photoName == null ? null : (await _file(moment.id, 'photo')).readAsBytes();

  @override
  Future<void> remove(String id) async {
    for (final kind in ['json', 'photo']) {
      final file = await _file(id, kind);
      if (file.existsSync()) await file.delete();
    }
  }
}
