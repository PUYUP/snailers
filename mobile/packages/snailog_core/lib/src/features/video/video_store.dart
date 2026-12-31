import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/network/api_providers.dart' show tokenStorageProvider;
import '../auth/application/auth_controller.dart';
import '../canvas/journal_sync.dart' show accountOf;
import 'video_piece.dart';
import '../../core/json.dart';

/// Where the videos are on this phone: `videos/<account>/`, with for each piece the video (`.mp4`)
/// and what it is (`.json`), which is written last. Only what has both is there.
class VideoStore {
  VideoStore(this._folder);

  VideoStore.of(String account)
    : this(() async {
        final support = await getApplicationSupportDirectory();
        return Directory('${support.path}/videos/$account');
      });

  final Future<Directory> Function() _folder;
  late final Future<Directory> _ready = _folder().then((folder) => folder.create(recursive: true));

  Future<File> _file(String id, String kind) async => File('${(await _ready).path}/$id.$kind');

  /// All that's here, the oldest first.
  Future<List<VideoPiece>> load() async {
    final pieces = <VideoPiece>[];
    await for (final file in (await _ready).list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final json = jsonOf(await file.readAsBytes()) as Map<String, Object?>;
        pieces.add(VideoPiece.fromJson(json));
      } on Object catch (error) {
        // Of a newer app, perhaps. What was recorded is never thrown away for it.
        debugPrint('Videos: ${file.path}: $error');
      }
    }
    return pieces..sort((a, b) => a.began.compareTo(b.began));
  }

  /// [from] is moved here.
  Future<VideoPiece> take(VideoPiece piece, File from) async {
    final to = await _file(piece.id, 'mp4');
    try {
      await from.rename(to.path);
    } on FileSystemException {
      // Another disk: it's copied, under another name until it's whole.
      final fresh = await from.copy('${to.path}.new');
      await fresh.rename(to.path);
      await from.delete();
    }
    final kept = piece.but(bytes: await to.length());
    await keep(kept);
    return kept;
  }

  /// What's known of it. Its video isn't touched, and needn't be here.
  Future<void> keep(VideoPiece piece) async {
    final file = await _file(piece.id, 'json');
    final fresh = File('${file.path}.new');
    await fresh.writeAsString(jsonEncode(piece.toJson()), flush: true);
    await fresh.rename(file.path);
  }

  /// Its video goes from this phone; what's known of it, and how it looks, stay.
  Future<void> letGo(VideoPiece piece) async {
    await keep(piece.but(here: false));
    final video = await file(piece.id);
    if (video.existsSync()) await video.delete();
  }

  Future<File> file(String id) => _file(id, 'mp4');

  /// Where a small picture of it is kept.
  Future<File> still(String id) => _file(id, 'jpg');

  /// The picture somebody chose for the video with this [take], until the server has it.
  Future<File> cover(String take) => _file('$take-cover', 'jpg');

  /// Something to know after the app was closed, or null for nothing any more.
  Future<void> note(String? text, {String of = 'going'}) async {
    final file = await _file(of, 'note');
    if (text != null) return file.writeAsString(text, flush: true).then((_) {});
    if (file.existsSync()) await file.delete();
  }

  Future<String?> noted({String of = 'going'}) async {
    final file = await _file(of, 'note');
    return file.existsSync() ? file.readAsString() : null;
  }

  Future<void> remove(String id) async {
    for (final kind in ['json', 'mp4', 'jpg']) {
      final file = await _file(id, kind);
      if (file.existsSync()) await file.delete();
    }
  }

  /// The account is gone, and all of it goes along.
  Future<void> erase() async {
    final folder = await _ready;
    if (folder.existsSync()) await folder.delete(recursive: true);
  }
}

/// Those of who is signed in.
final videoStoreProvider = FutureProvider<VideoStore>((ref) async {
  ref.watch(authControllerProvider.select((status) => status.value));
  return VideoStore.of(await accountOf(ref.watch(tokenStorageProvider)) ?? 'nobody');
});
