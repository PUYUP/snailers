import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'outbox_store.dart';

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
    await for (final file in (await _ready).list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        moments.add(
          PendingMoment.fromJson(jsonDecode(await file.readAsString()) as Map<String, Object?>),
        );
      } on Object catch (error) {
        debugPrint('Live outbox: $error');
      }
    }
    return moments..sort((a, b) => a.at.compareTo(b.at));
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
