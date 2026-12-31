import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'aac.dart';
import 'share/share_wish.dart';
import 'sound_piece.dart';
import 'two/room_log.dart';
import '../../core/json.dart';

/// Where recordings are on this phone. An evening of sound is large, so nothing of it is ever
/// held in the memory: it's written as it comes.
abstract interface class SoundStore {
  /// All that's here, those still [SoundPiece.open] too: they're from when the app was gone
  /// in the middle, and [seal] makes them whole.
  Future<List<SoundPiece>> load();

  /// Room for a piece that's being recorded.
  Future<SoundWriter> begin(SoundPiece piece);

  /// What's known of it by now.
  Future<void> keep(SoundPiece piece);

  /// It's complete: from now on it can be played. Null when there turned out to be no sound in
  /// it, and it's gone.
  Future<SoundPiece?> seal(SoundPiece piece);

  /// The file to play it from. Null when it isn't here.
  Future<File?> file(String id);
  Future<void> remove(String id);

  /// Its sound is in the cloud and not needed here: only what's known of it stays.
  Future<void> letGo(SoundPiece piece);

  /// A whole one that came from somewhere else: [from] is moved here.
  Future<void> take(SoundPiece piece, File from);

  /// What another phone recorded for this one and isn't here yet.
  Future<List<RoomLog>> rooms();
  Future<void> keepRoom(RoomLog log);
  Future<void> dropRoom(String id);

  /// What was chosen for others to hear and the server doesn't have yet, the oldest first. The
  /// file of one, [from], is copied here.
  Future<List<ShareWish>> wishes();
  Future<void> keepWish(ShareWish wish, {File? from});
  Future<File?> wishFile(String id);
  Future<void> dropWish(String id);

  /// What the server said the last time about what others hear, or about another thing.
  Future<String?> note([String about]);
  Future<void> keepNote(String text, [String about]);

  /// The account is gone, and all of it goes along.
  Future<void> erase();
}

abstract interface class SoundWriter {
  /// Throws when there's no more room.
  Future<void> add(Uint8List bytes);
  Future<void> close();
}

/// Of who is signed in: `sounds/<account>/`, with for each piece what it is (`.json`) and what
/// was heard (`.m4a`; `.aac` as long as it's being recorded).
class FileSoundStore implements SoundStore {
  FileSoundStore(this._folder);

  FileSoundStore.of(String account)
    : this(() async {
        final support = await getApplicationSupportDirectory();
        return Directory('${support.path}/sounds/$account');
      });

  final Future<Directory> Function() _folder;
  late final Future<Directory> _ready = _folder().then((folder) => folder.create(recursive: true));

  Future<File> _file(String id, String kind) async => File('${(await _ready).path}/$id.$kind');

  @override
  Future<List<SoundPiece>> load() async {
    final pieces = <SoundPiece>[];
    await for (final file in (await _ready).list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final json = jsonOf(await file.readAsBytes()) as Map<String, Object?>;
        final piece = SoundPiece.fromJson(json);
        pieces.add(piece);
        if (piece.open) continue;
        // The app was gone just before this could be thrown away.
        final raw = await _file(piece.id, 'aac');
        if (raw.existsSync()) await raw.delete();
      } on Object catch (error) {
        // Of a newer app, perhaps. What was recorded is never thrown away for it.
        debugPrint('Sounds: ${file.path}: $error');
      }
    }
    return pieces..sort((a, b) => a.began.compareTo(b.began));
  }

  @override
  Future<SoundWriter> begin(SoundPiece piece) async {
    await keep(piece);
    return _FileWriter(await (await _file(piece.id, 'aac')).open(mode: FileMode.append));
  }

  @override
  Future<void> keep(SoundPiece piece) async =>
      _write(await _file(piece.id, 'json'), jsonEncode(piece.toJson()));

  /// Under another name until it's whole.
  static Future<void> _write(File file, String text) async {
    await file.parent.create(recursive: true);
    final fresh = File('${file.path}.new');
    await fresh.writeAsString(text, flush: true);
    await fresh.rename(file.path);
  }

  @override
  Future<SoundPiece?> seal(SoundPiece piece) async {
    final (raw, whole) = (await _file(piece.id, 'aac'), await _file(piece.id, 'm4a'));
    final size = await m4aOf(raw, whole);
    if (size == null) {
      // Closed in between: it was whole already.
      if (whole.existsSync()) return _kept(piece, piece.ms, await whole.length());
      await remove(piece.id);
      return null;
    }
    final kept = await _kept(piece, size.ms, size.bytes);
    await raw.delete();
    return kept;
  }

  Future<SoundPiece> _kept(SoundPiece piece, int ms, int bytes) async {
    final done = piece.but(ms: ms, bytes: bytes, open: false);
    await keep(done);
    return done;
  }

  @override
  Future<File?> file(String id) async {
    final file = await _file(id, 'm4a');
    return file.existsSync() ? file : null;
  }

  @override
  Future<void> remove(String id) async {
    for (final kind in ['json', 'aac', 'm4a']) {
      final file = await _file(id, kind);
      if (file.existsSync()) await file.delete();
    }
  }

  @override
  Future<void> letGo(SoundPiece piece) async {
    await keep(piece);
    final file = await _file(piece.id, 'm4a');
    if (file.existsSync()) await file.delete();
  }

  @override
  Future<void> take(SoundPiece piece, File from) async {
    final fresh = File('${(await _file(piece.id, 'm4a')).path}.new');
    await from.copy(fresh.path);
    await fresh.rename((await _file(piece.id, 'm4a')).path);
    await keep(piece);
  }

  /// In a folder of their own.
  Future<File> _room(String id) async => File('${(await _ready).path}/rooms/$id.json');

  @override
  Future<List<RoomLog>> rooms() async {
    final folder = Directory('${(await _ready).path}/rooms');
    if (!folder.existsSync()) return const [];
    final logs = <RoomLog>[];
    await for (final file in folder.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        logs.add(RoomLog.fromJson((jsonOf(await file.readAsBytes()) as Map).cast()));
      } on Object catch (error) {
        debugPrint('Sounds: ${file.path}: $error');
      }
    }
    return logs;
  }

  Future<void> _writing = Future.value();

  /// One after the other: a page turned right after a pause is written after it as well.
  @override
  Future<void> keepRoom(RoomLog log) {
    final text = jsonEncode(log.toJson());
    return _writing = _writing
        .then((_) async {
          await _write(await _room(log.id), text);
        })
        .catchError((Object error) => debugPrint('Sounds: $error'));
  }

  @override
  Future<void> dropRoom(String id) => _writing = _writing
      .then((_) async {
        final file = await _room(id);
        if (file.existsSync()) await file.delete();
      })
      .catchError((Object error) => debugPrint('Sounds: $error'));

  Future<File> _share(String name) async => File('${(await _ready).path}/shares/$name');

  @override
  Future<List<ShareWish>> wishes() async {
    final folder = Directory('${(await _ready).path}/shares/wishes');
    if (!folder.existsSync()) return const [];
    final found = <(DateTime, ShareWish)>[];
    await for (final file in folder.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final json = (jsonOf(await file.readAsBytes()) as Map).cast<String, Object?>();
        found.add((file.lastModifiedSync(), ShareWish.fromJson(json)));
      } on Object catch (error) {
        debugPrint('Sounds: ${file.path}: $error');
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, wish) in found) wish];
  }

  @override
  Future<void> keepWish(ShareWish wish, {File? from}) async {
    if (from != null) {
      final file = await _share('wishes/${wish.id}.m4a');
      await file.parent.create(recursive: true);
      await from.copy(file.path);
    }
    await _write(await _share('wishes/${wish.id}.json'), jsonEncode(wish.toJson()));
  }

  @override
  Future<File?> wishFile(String id) async {
    final file = await _share('wishes/$id.m4a');
    return file.existsSync() ? file : null;
  }

  @override
  Future<void> dropWish(String id) async {
    for (final kind in ['json', 'm4a']) {
      final file = await _share('wishes/$id.$kind');
      if (file.existsSync()) await file.delete();
    }
  }

  @override
  Future<String?> note([String about = 'mine']) async {
    final file = await _share('$about.json');
    return file.existsSync() ? file.readAsString() : null;
  }

  @override
  Future<void> keepNote(String text, [String about = 'mine']) async =>
      _write(await _share('$about.json'), text);

  @override
  Future<void> erase() async {
    final folder = await _ready;
    if (folder.existsSync()) await folder.delete(recursive: true);
  }
}

/// About a second at a time goes to the disk.
class _FileWriter implements SoundWriter {
  _FileWriter(this._file);

  final RandomAccessFile _file;
  final _waiting = BytesBuilder(copy: false);
  Future<void> _doing = Future.value();

  static const _together = 4000;

  @override
  Future<void> add(Uint8List bytes) {
    _waiting.add(bytes);
    return _waiting.length < _together ? Future.value() : _write();
  }

  Future<void> _write() {
    final bytes = _waiting.takeBytes();
    if (bytes.isEmpty) return _doing;
    final Future<void> done = _doing.then((_) => _file.writeFrom(bytes));
    _doing = done.then((_) {}, onError: (_) {});
    return done;
  }

  @override
  Future<void> close() async {
    try {
      await _write();
    } finally {
      await _file.close();
    }
  }
}

/// For tests, and where there's no microphone.
class MemorySoundStore implements SoundStore {
  final pieces = <String, SoundPiece>{};
  final heard = <String, BytesBuilder>{};

  @override
  Future<List<SoundPiece>> load() async => [...pieces.values];

  @override
  Future<SoundWriter> begin(SoundPiece piece) async {
    pieces[piece.id] = piece;
    return _MemoryWriter(heard[piece.id] = BytesBuilder());
  }

  @override
  Future<void> keep(SoundPiece piece) async => pieces[piece.id] = piece;

  @override
  Future<SoundPiece?> seal(SoundPiece piece) async {
    final frames = AdtsCutter();
    final count = frames.add(heard[piece.id]?.toBytes() ?? Uint8List(0)).length;
    if (count == 0) {
      await remove(piece.id);
      return null;
    }
    return pieces[piece.id] = piece.but(
      ms: frames.kind!.lasting(count),
      bytes: heard[piece.id]!.length,
      open: false,
    );
  }

  @override
  Future<File?> file(String id) async =>
      pieces.containsKey(id) && !pieces[id]!.open && pieces[id]!.here ? File('$id.m4a') : null;

  @override
  Future<void> remove(String id) async {
    pieces.remove(id);
    heard.remove(id);
  }

  final logs = <String, Object?>{};

  @override
  Future<void> letGo(SoundPiece piece) => keep(piece);

  @override
  Future<void> take(SoundPiece piece, File from) async => pieces[piece.id] = piece;

  @override
  Future<List<RoomLog>> rooms() async => [
    for (final log in logs.values) RoomLog.fromJson((jsonDecode(log! as String) as Map).cast()),
  ];

  @override
  Future<void> keepRoom(RoomLog log) async => logs[log.id] = jsonEncode(log.toJson());

  @override
  Future<void> dropRoom(String id) async => logs.remove(id);

  final kept = <String, Object?>{};
  final files = <String, File>{};
  final notes = <String, String>{};
  String? get noted => notes['mine'];

  @override
  Future<List<ShareWish>> wishes() async => [
    for (final wish in kept.values) ShareWish.fromJson((jsonDecode(wish! as String) as Map).cast()),
  ];

  @override
  Future<void> keepWish(ShareWish wish, {File? from}) async {
    kept[wish.id] = jsonEncode(wish.toJson());
    if (from == null) return;
    files[wish.id] = await from.copy('${Directory.systemTemp.path}/${wish.id}.m4a');
  }

  @override
  Future<File?> wishFile(String id) async => files[id];

  @override
  Future<void> dropWish(String id) async {
    kept.remove(id);
    await files.remove(id)?.delete();
  }

  @override
  Future<String?> note([String about = 'mine']) async => notes[about];

  @override
  Future<void> keepNote(String text, [String about = 'mine']) async => notes[about] = text;

  @override
  Future<void> erase() async {
    kept.clear();
    files.clear();
    notes.clear();
    logs.clear();
    pieces.clear();
    heard.clear();
  }
}

class _MemoryWriter implements SoundWriter {
  _MemoryWriter(this._all);

  final BytesBuilder _all;

  @override
  Future<void> add(Uint8List bytes) async => _all.add(bytes);

  @override
  Future<void> close() async {}
}

/// One for each account on this phone; in a browser they're only there as long as it's open.
SoundStore Function(String account) deviceSounds() {
  final stores = <String, SoundStore>{};
  return (account) => stores[account] ??= kIsWeb ? MemorySoundStore() : FileSoundStore.of(account);
}
