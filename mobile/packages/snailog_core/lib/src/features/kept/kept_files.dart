import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:snailog_api/api_v1.dart' show ItemDetail;

import 'kept_pictures.dart';
import 'kept_rules.dart' show Json;
import 'kept_store.dart';
import 'picture_files.dart';
import '../../core/json.dart';

Future<KeptStore?> openKept(String account) async {
  final support = await getApplicationSupportDirectory();
  // An iPhone would put them in its backup there.
  final loose = Platform.isIOS ? await getApplicationCacheDirectory() : support;
  return KeptFiles.open(
    Directory('${support.path}/kept/$account'),
    pictures: Directory('${loose.path}/pictures/$account'),
  );
}

/// The copy is three files that are only ever written at the end: a row on each line, and the
/// last one with an id is the one that counts. So nothing is lost when the phone gives up in
/// the middle of it. `mark.json` says how far they go; without it they aren't whole.
///
///     items.log  usages.log  events.log  mark.json
///     coming/    the same, of a new copy that's on its way
///     acts/      what the server has yet to hear: `<number>.json`, with `.photo` and `.thumb`,
///                then `.photo1`...
///
/// The pictures are in a folder of their own.
class KeptFiles implements KeptStore {
  KeptFiles._(this._folder, this._loose) : pictures = PictureFiles(_loose);

  static Future<KeptFiles> open(Directory folder, {Directory? pictures}) async {
    await Directory('${folder.path}/acts').create(recursive: true);
    final files = KeptFiles._(folder, pictures ?? Directory('${folder.path}/pictures'));
    // It had arrived, and the app was closed before it was in its place.
    if (File('${folder.path}/coming/whole').existsSync()) await files._move();
    return files;
  }

  static const _names = ['items', 'usages', 'events'];

  final Directory _folder, _loose;
  Directory get _coming => Directory('${_folder.path}/coming');
  Directory get _acts => Directory('${_folder.path}/acts');

  static File _in(Directory folder, String name) => File('${folder.path}/$name');

  /// Whole, or as it was before.
  static Future<void> _write(File file, String text) async {
    final next = File('${file.path}.next');
    await next.writeAsString(text, flush: true);
    await next.rename(file.path);
  }

  static Future<Json?> _markOf(Directory folder) async {
    try {
      final file = _in(folder, 'mark.json');
      return file.existsSync() ? jsonOf(await file.readAsBytes()) as Json : null;
    } on Object catch (error) {
      debugPrint('kept: $error');
      return null;
    }
  }

  // --------------------------------------------------------------------- the copy ----

  KeptMark? _mark;
  bool _read = false;

  @override
  Future<KeptMark?> mark() async {
    if (_read) return _mark;
    _read = true;
    final mark = await _markOf(_folder);
    if (mark == null || !await _stillFits()) return _mark = null;
    _lean = mark['lean'] as int?;
    return _mark = KeptMark.fromJson(mark);
  }

  /// Whether this version of the app can read what one before it wrote: the oldest row is the
  /// first that can't be.
  Future<bool> _stillFits() async {
    final items = _in(_folder, 'items.log');
    if (!items.existsSync()) return true;
    try {
      final lines = items.openRead().transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        if (line.isEmpty) continue;
        ItemDetail.fromJson(jsonDecode(line) as Json);
        break;
      }
      return true;
    } on Object catch (error) {
      debugPrint('kept: from another version: $error');
      return false;
    }
  }

  @override
  Future<KeptMark?> coming() async {
    final mark = await _markOf(_coming);
    return mark == null ? null : KeptMark.fromJson(mark);
  }

  /// Events come again each time, for the last few minutes. Once is enough.
  final _known = <String>{};

  @override
  Future<void> add(KeptPart part, KeptMark mark, {bool coming = false}) async {
    final folder = coming ? _coming : _folder;
    if (coming) await folder.create(recursive: true);
    final events = [
      for (final event in part.events)
        if (coming || _known.add('${event['id']}')) event,
    ];
    await _append(_in(folder, 'items.log'), part.items);
    await _append(_in(folder, 'usages.log'), part.usages);
    await _append(_in(folder, 'events.log'), events);
    if (coming) return _write(_in(folder, 'mark.json'), jsonEncode(mark.toJson()));
    final size = await _size(), lean = _lean ??= size;
    await _write(_in(folder, 'mark.json'), jsonEncode({...mark.toJson(), 'lean': lean}));
    _mark = mark;
    _read = true;
    if (size > lean * 2 + (1 << 20)) {
      // Who never needs the copy doesn't make it any leaner by reading it.
      await rows();
      _lean = null;
    }
  }

  /// How big it was without rows that were replaced since.
  int? _lean;

  Future<int> _size() async {
    var size = 0;
    for (final name in ['items', 'usages']) {
      final file = _in(_folder, '$name.log');
      if (file.existsSync()) size += await file.length();
    }
    return size;
  }

  static Future<void> _append(File file, List<Json> rows) async {
    if (rows.isEmpty) return;
    final to = await file.open(mode: FileMode.append);
    try {
      final length = await to.length();
      final text = StringBuffer();
      if (length > 0 && !await _endsWell(file, length)) text.writeln();
      for (final row in rows) {
        text.writeln(jsonEncode(row));
      }
      await to.writeString('$text');
      await to.flush();
    } finally {
      await to.close();
    }
  }

  /// Half a line, from when the phone gave up in the middle of one, stays by itself.
  static Future<bool> _endsWell(File file, int length) async {
    final from = await file.open();
    try {
      await from.setPosition(length - 1);
      return await from.readByte() == 0x0A;
    } finally {
      await from.close();
    }
  }

  @override
  Future<void> arrived() async {
    // Each of them is there, also without a row: what isn't there any more was moved already.
    for (final name in _names) {
      await _in(_coming, '$name.log').create();
    }
    await _in(_coming, 'whole').writeAsString('', flush: true);
    await _move();
    _mark = null;
    _lean = null;
    _read = false;
    _known.clear();
  }

  /// The mark goes first and comes last: in between there's no copy, rather than half of two.
  /// Goes on where it was when the app was closed in the middle of it.
  Future<void> _move() async {
    final mark = _in(_folder, 'mark.json'), next = _in(_coming, 'mark.json');
    if (next.existsSync()) {
      if (mark.existsSync()) await mark.delete();
      for (final name in _names) {
        final rows = _in(_coming, '$name.log');
        if (rows.existsSync()) await rows.rename(_in(_folder, '$name.log').path);
      }
      await next.rename(mark.path);
    }
    await _coming.delete(recursive: true);
  }

  @override
  Future<void> renew() async {
    _mark = null;
    _read = true;
    final mark = _in(_folder, 'mark.json');
    if (mark.existsSync()) await mark.delete();
    if (_coming.existsSync()) await _coming.delete(recursive: true);
  }

  @override
  Future<KeptRows> rows() async {
    final folder = _folder.path;
    final (items, usages, leaner) = await Isolate.run(() => readRows(folder));
    if (leaner) debugPrint('kept: wrote the copy anew');
    return (items: items, usages: usages);
  }

  @override
  PictureFiles pictures;

  @override
  Future<({List<String> missing, Map<String, int> kinds, int pictures})> missing() async {
    final folder = _folder.path, here = await pictures.names();
    return Isolate.run(() => missingPictures(readRows(folder).$1.values, here));
  }

  @override
  Future<List<Json>> happened(String item) {
    final path = _in(_folder, 'events.log').path;
    return Isolate.run(() => _eventsOf(path, item));
  }

  static List<Json> _eventsOf(String path, String item) {
    final file = File(path);
    if (!file.existsSync()) return const [];
    final found = <String, Json>{};
    // Read by the line, without making something of those about the other items.
    for (final line in const LineSplitter().convert(
      utf8.decode(file.readAsBytesSync(), allowMalformed: true),
    )) {
      if (!line.contains(item)) continue;
      final event = _row(utf8.encode(line));
      if (event != null && event['item'] == item) found['${event['id']}'] = event;
    }
    return found.values.toList();
  }

  static const _newLine = 10;

  static Json? _row(Uint8List line) {
    try {
      return jsonOf(line) as Json;
    } on Object {
      return null; // half a line
    }
  }

  /// Everything there is. When most of a file is rows that were replaced since, it's written
  /// anew without them.
  @visibleForTesting
  static (Map<String, Json>, Map<String, Json>, bool) readRows(String folder) {
    var leaner = false;
    Map<String, Json> read(String name, {bool Function(Json row)? fits}) {
      final file = File('$folder/$name.log');
      if (!file.existsSync()) return {};
      final rows = <String, Json>{};
      final bytes = file.readAsBytesSync();
      var lines = 0, from = 0;
      while (from < bytes.length) {
        var end = bytes.indexOf(_newLine, from);
        if (end < 0) end = bytes.length;
        final row = _row(Uint8List.sublistView(bytes, from, end));
        if (row != null && (fits == null || fits(row))) rows['${row['id']}'] = row;
        from = end + 1;
        lines++;
      }
      if (lines > rows.length * 2 && (lines > 200 || bytes.length > 1 << 20)) {
        final next = File('${file.path}.next')
          ..writeAsStringSync([for (final row in rows.values) '${jsonEncode(row)}\n'].join());
        next.renameSync(file.path);
        leaner = true;
      }
      return rows;
    }

    final items = read(
      'items',
      fits: (row) {
        try {
          ItemDetail.fromJson(row);
          return true;
        } on Object {
          return false; // from another version of the app
        }
      },
    );
    return (items, read('usages'), leaner);
  }

  // --------------------------------------------------------------------- the acts ----

  File _act(KeptAct act, String kind) => _in(_acts, '${act.number}.$kind');

  @override
  Future<List<KeptAct>> acts() async {
    final acts = <KeptAct>[];
    await for (final file in _acts.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        acts.add(KeptAct.fromJson(jsonOf(await file.readAsBytes()) as Json));
      } on Object catch (error) {
        debugPrint('kept: an act can’t be read: $error');
      }
    }
    return acts..sort((a, b) => a.number.compareTo(b.number));
  }

  @override
  Future<void> keep(KeptAct act, {List<PhotoBytes> photos = const []}) async {
    // The photos first: what's written down is there.
    for (final (at, (photo, thumbnail)) in photos.indexed) {
      await _act(act, _nth('photo', at)).writeAsBytes(photo, flush: true);
      await _act(act, _nth('thumb', at)).writeAsBytes(thumbnail, flush: true);
    }
    await _write(_act(act, 'json'), jsonEncode(act.toJson()));
  }

  static String _nth(String kind, int at) => at == 0 ? kind : '$kind$at';

  @override
  Future<PhotoBytes?> photo(KeptAct act, [int at = 0]) async {
    try {
      return (
        await _act(act, _nth('photo', at)).readAsBytes(),
        await _act(act, _nth('thumb', at)).readAsBytes(),
      );
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> forget(KeptAct act) async {
    for (final kind in [
      'json',
      for (var at = 0; at < math.max(1, act.photos.length); at++) ...[
        _nth('photo', at),
        _nth('thumb', at),
      ],
    ]) {
      final file = _act(act, kind);
      if (file.existsSync()) await file.delete();
    }
  }

  File _note(String name) => _in(_folder, '$name.note.json');

  @override
  Future<Json?> note(String name) async {
    try {
      final file = _note(name);
      return file.existsSync() ? jsonOf(await file.readAsBytes()) as Json : null;
    } on Object catch (error) {
      debugPrint('kept: $error');
      return null;
    }
  }

  @override
  Future<void> writeNote(String name, Json note) => _write(_note(name), jsonEncode(note));

  @override
  Future<void> clear() async {
    _mark = null;
    _lean = null;
    _known.clear();
    if (_folder.existsSync()) await _folder.delete(recursive: true);
    await pictures.clear();
    pictures = PictureFiles(_loose);
    await _acts.create(recursive: true);
  }
}
