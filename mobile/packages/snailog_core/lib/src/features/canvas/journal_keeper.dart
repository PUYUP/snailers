import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart' show sha1;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:snailog_api/api_v1.dart'
    show
        Change,
        JournalClient,
        KeepAllRequest,
        KeepRequest,
        PageWriteRequest,
        PictureAddress,
        PictureRequest,
        PictureTokensRequest,
        PicturesRequest,
        RecordingWriteRequest;

import '../../core/network/photo_upload.dart';
import 'merge.dart';
import 'recording.dart';
import 'shelf.dart';
import 'things.dart';
import 'thumbs.dart' show picturesOn;

/// What the server had of a page the last time, thing by thing.
class _KeptPage {
  _KeptPage(this.revision, this.things, this.paper, {this.at, this.pictures = const []});

  factory _KeptPage.fromJson(Json json) => _KeptPage(
    json['r']! as int,
    (json['things']! as Json).cast<String, String>(),
    json['paper']! as String,
    at: json['at'] as int?,
    pictures: [...(json['pictures']! as List<Object?>).cast<String>()],
  );

  int revision;

  /// The mark of each thing, from the lowest to the topmost. [unknown] for one that only a
  /// newer app can read: it stays where it is.
  final Map<String, String> things;
  final String paper;

  /// When the file was written that this is about; null: to be looked at.
  int? at;
  final List<String> pictures;

  static const unknown = '?';

  Json toJson() => {
    'r': revision,
    'things': things,
    'paper': paper,
    'at': ?at,
    'pictures': pictures,
  };
}

/// Keeps a [Shelf] and the database of the server the same: everything goes there by itself,
/// each thing on a page too, and only what has changed since the last time (`kept.json` is
/// what the server had then). First what's new there is taken in, then what's new here goes
/// out; what was changed on both is brought together, thing by thing.
class JournalKeeper {
  JournalKeeper(this.shelf, this._server, this._storage) {
    shelf.onMissing = bring;
  }

  final Shelf shelf;
  final JournalClient _server;

  /// For the pictures: without our sign-in, the address itself is the key.
  final Dio _storage;

  /// To raise when the app learns of another kind of thing: pages with something it didn't
  /// know are fetched again then.
  static const _knows = 1;
  static const _atOnce = 100, _atMost = 3 << 20;

  int _revision = 0;

  /// Of everything but pages, by `kind id`: its revision and what it was, null for gone.
  final Map<String, (int, Json?)> _kept = {};
  final Map<String, _KeptPage> _pages = {};

  /// Pages that are newer on the server, to fetch, with their revision there. Those of a book
  /// that isn't here yet wait for it.
  final Map<String, int> _toFetch = {};
  bool get _behind => _toFetch.keys.any(shelf.allPages.toSet().contains);

  /// Pictures that are on the server.
  final Set<String> _pictures = {};

  /// What the server won't have, as it was then: not sent again until it's another.
  final Map<String, Object?> _refused = {};

  bool _open = false;
  bool _closed = false;

  /// Something changed on both sides while a page was in hand: to be settled after that.
  bool _unsettled = false;

  /// No longer: the account was left.
  void close() {
    _closed = true;
    if (shelf.onMissing == bring) shelf.onMissing = null;
  }

  // -------------------------------------------------------------- what the server had ----

  Future<void> _read() async {
    if (_open) return;
    _open = true;
    // The shelf couldn't be read: what's missing on it wasn't thrown away.
    if (shelf.anew) return;
    try {
      final json = jsonDecode(await shelf.keptFile.readAsString()) as Json;
      _revision = json['revision']! as int;
      for (final MapEntry(:key, :value) in (json['kept']! as Json).entries) {
        final [revision, data] = value! as List<Object?>;
        _kept[key] = (revision! as int, data as Json?);
      }
      for (final MapEntry(:key, :value) in (json['pages']! as Json).entries) {
        _pages[key] = _KeptPage.fromJson(value! as Json);
      }
      _toFetch.addAll((json['fetch']! as Json).cast());
      _pictures.addAll((json['pictures']! as List<Object?>).cast());
      _recordings.addAll((json['recordings'] as List<Object?>? ?? const []).cast());
      if (json['knows'] != _knows) {
        for (final MapEntry(:key, :value) in _pages.entries) {
          if (value.things.containsValue(_KeptPage.unknown)) _toFetch[key] = value.revision;
        }
      }
    } on Object {
      _forget();
    }
  }

  /// The furthest the server has been, by all it told us.
  int get _seen => [
    _revision,
    for (final (revision, _) in _kept.values) revision,
    for (final page in _pages.values) page.revision,
  ].reduce(math.max);

  void _forget() {
    _revision = 0;
    _kept.clear();
    _pages.clear();
    _toFetch.clear();
    _pictures.clear();
    _recordings.clear();
  }

  Future<void> _write() async {
    final text = jsonEncode({
      'knows': _knows,
      'revision': _revision,
      'kept': {
        for (final MapEntry(:key, value: (revision, data)) in _kept.entries) key: [revision, data],
      },
      'pages': _pages,
      'fetch': _toFetch,
      'pictures': [..._pictures],
      'recordings': [..._recordings],
    });
    final fresh = File('${shelf.keptFile.path}.new');
    await fresh.writeAsString(text, flush: true);
    await fresh.rename(shelf.keptFile.path);
  }

  // ------------------------------------------------------------------------- one round ----

  /// Whether all is the same on both sides afterwards. Throws when the server can't be
  /// reached; what was done until then counts.
  Future<bool> run() async {
    await _read();
    try {
      for (var round = 0; round < 6 && !_closed; round++) {
        await _pull();
        _unsettled = false;
        await _pushThings();
        await _pushPages();
        // Changed on both: once more, unless a page is in hand.
        if (!_unsettled || shelf.inHand) break;
      }
      if (shelf.anew && !_closed) {
        await shelf.save();
        shelf.anew = false;
      }
      await _write();
      await _bringPictures();
      await _bringRecordings();
      await _learnTimes();
      await _fetchPictures();
      await _clear();
    } finally {
      if (!_closed) await _write();
    }
    return !_closed && !_unsettled && !_behind && _refused.isEmpty;
  }

  // ------------------------------------------------------------------------ taking in ----

  Future<void> _pull() async {
    var changed = false;
    for (var more = true; more && !_closed;) {
      if (shelf.inHand) return;
      final news = await _server.journalChangesRetrieve(after: _revision);
      if (news.revision < _seen) {
        // Another server than before, or an empty one: it gets everything anew.
        _forget();
        continue;
      }
      // Someone took a page in hand meanwhile: later.
      if (_closed || shelf.inHand) return;
      for (final change in news.changes) {
        changed |= _take(change);
      }
      _revision = news.revision;
      more = news.more;
    }
    if (_closed) return;
    if (_kept.entries.any((one) => one.key.startsWith('book ') && one.value.$2 != null)) {
      final before = shelf.books.length;
      shelf.dropUntouched();
      changed |= shelf.books.length != before;
    }
    if (changed) {
      shelf.settle();
      await shelf.save();
      shelf.arrived.value++;
    }
    for (final page in [..._toFetch.keys]) {
      if (_closed || shelf.inHand) return;
      await _fetch(page);
    }
  }

  /// Whether that did something to the shelf.
  bool _take(Change change) {
    if (change.kind == 'picture') {
      change.removed ? _pictures.remove(change.key) : _pictures.add(change.key);
      return false;
    }
    if (change.kind == 'page') return _takePage(change);
    if (!const {
      'book',
      'sticker',
      'stamp',
      'washi',
      'paper',
      'layout',
      'palette',
      'tags',
      'post',
      'roll',
    }.contains(change.kind)) {
      return false; // of a newer app
    }
    final name = '${change.kind} ${change.key}';
    final (revision, base) = _kept[name] ?? (-1, null);
    if (revision == change.revision) return false; // our own
    final Json? theirs;
    try {
      theirs = change.removed ? null : KeptShelf.asKept(change.kind, change.key, change.data);
    } on Object catch (error) {
      debugPrint('journal: can’t read $name: $error');
      return false;
    }
    final mine = shelf.entities[name];
    final now = same(mine, base)
        ? theirs
        : mergeData(change.kind, base: base, mine: mine, theirs: theirs);
    _kept[name] = (change.revision, theirs);
    if (same(now, mine)) return false;
    shelf.take(change.kind, change.key, now);
    return true;
  }

  bool _takePage(Change change) {
    final page = change.key;
    if (!change.removed) {
      if (_pages[page]?.revision != change.revision) _toFetch[page] = change.revision;
      return false;
    }
    _tornOut(page);
    return true;
  }

  void _tornOut(String page) {
    _pages.remove(page);
    _toFetch.remove(page);
    // Not one of its pages on the server either: that's no news about the book.
    for (final MapEntry(:key, value: (_, data)) in _kept.entries) {
      if (key.startsWith('book ')) (data?['pages'] as List<Object?>?)?.remove(page);
    }
    shelf.dropPage(page);
  }

  Future<void> _fetch(String page) async {
    if (!shelf.allPages.contains(page)) {
      // Torn out here, and that still has to be told; or its book comes later.
      if (_pages[page] case final known?) {
        known.revision = _toFetch.remove(page)!;
      }
      return;
    }
    final Json fetched;
    final List<Json> all;
    final int revision;
    try {
      final got = await _server.journalPagesRetrieve(key: page);
      (fetched, all, revision) = (got.paper, got.things, got.revision);
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
      _toFetch.remove(page); // nothing on it yet
      return;
    }
    final leaf = Leaf.fromJson({'paper': fetched, 'things': all});
    final theirs = _marked(leaf);
    final marks = <String, String>{
      for (final one in all) '${one['id']}': theirs[one['id']]?.$1 ?? _KeptPage.unknown,
    };
    final paper = jsonEncode(leaf.paper.toJson());
    while (true) {
      final times = shelf.timesWritten(page);
      final here = await shelf.readable(page);
      if (_closed || shelf.inHand || !shelf.allPages.contains(page)) return;
      if (shelf.timesWritten(page) != times) continue;
      final merged = here == null
          ? leaf
          : _merge(_pages[page], here, leaf, theirs: theirs, marks: marks, paper: paper);
      _pages[page] = _KeptPage(revision, marks, paper, pictures: _own(leaf));
      _toFetch.remove(page);
      if (here == null || jsonEncode(merged.toJson()) != jsonEncode(here.toJson())) {
        await shelf.write(page, merged);
        await shelf.save();
        shelf.arrived.value++;
      }
      return;
    }
  }

  static Leaf _merge(
    _KeptPage? base,
    Leaf mine,
    Leaf other, {
    required Map<String, (String, Thing)> theirs,
    required Map<String, String> marks,
    required String paper,
  }) {
    final had = base?.things ?? const <String, String>{};
    final here = _marked(mine);
    final kept = <String, Thing>{};
    for (final id in {...marks.keys, ...here.keys}) {
      final (before, now, there) = (had[id], here[id]?.$1, theirs[id]?.$1);
      final thing = now == before
          ? theirs[id]?.$2
          : there == before
          ? here[id]?.$2
          : here[id]?.$2 ?? theirs[id]?.$2;
      if (thing != null) kept[id] = thing;
    }
    final order = mergeOrder([...had.keys], [...here.keys], [...theirs.keys], kept.keys.toSet());
    final myPaper = jsonEncode(mine.paper.toJson());
    return Leaf(
      paper: base != null && myPaper != base.paper ? mine.paper : other.paper,
      things: [for (final id in order) kept[id]!],
    );
  }

  /// Each thing with its mark: another one as soon as anything about it is.
  static Map<String, (String, Thing)> _marked(Leaf leaf) => {
    for (final thing in leaf.things) thing.id: (_mark(jsonEncode(thing.toJson())), thing),
  };
  static String _mark(String json) =>
      base64Url.encode(sha1.convert(utf8.encode(json)).bytes.sublist(0, 9));

  // ------------------------------------------------------------------------- bringing ----

  Future<void> _pushThings() async {
    final now = shelf.entities;
    final alive = shelf.allPages.toSet();
    final changes = <(KeepRequest, Json?)>[
      for (final MapEntry(:key, :value) in now.entries)
        if (!same(_kept[key]?.$2, value) && !same(_refused[key], value))
          (_change(key, _kept[key]?.$1 ?? 0, value), value),
      for (final MapEntry(:key, value: (revision, data)) in _kept.entries)
        if (data != null && !now.containsKey(key)) (_change(key, revision, null), null),
      // After the books: a page can have gone to another one.
      for (final MapEntry(:key, :value) in _pages.entries)
        if (!alive.contains(key)) (_change('page $key', value.revision, null), null),
    ];
    while (changes.isNotEmpty && !_closed) {
      var (count, size) = (0, 0);
      while (count < math.min(changes.length, _atOnce) && size < _atMost) {
        size += jsonEncode(changes[count++].$2).length;
      }
      final some = changes.sublist(0, count);
      changes.removeRange(0, count);
      await _keep(some);
    }
  }

  static KeepRequest _change(String name, int base, Json? data) {
    final space = name.indexOf(' ');
    return KeepRequest(
      kind: name.substring(0, space),
      key: name.substring(space + 1),
      base2: base,
      removed: data == null,
      data: data ?? const {},
    );
  }

  Future<void> _keep(List<(KeepRequest, Json?)> some) async {
    final List<Change> answers;
    final List<bool> saved;
    try {
      final kept = await _server.journalChangesCreate(
        body: KeepAllRequest(changes: [for (final (change, _) in some) change]),
      );
      answers = [
        for (final one in kept.changes)
          Change(
            kind: one.kind,
            key: one.key,
            revision: one.revision,
            removed: one.removed,
            data: one.data,
          ),
      ];
      saved = [for (final one in kept.changes) one.saved];
    } on DioException catch (error) {
      if (!_wontHave(error)) rethrow;
      if (some.length > 1) {
        // One of them: the others don't have to wait for it.
        for (final one in some) {
          await _keep([one]);
        }
        return;
      }
      final (change, data) = some.single;
      debugPrint('journal: ${change.kind} ${change.key} refused: ${error.response?.data}');
      _refused['${change.kind} ${change.key}'] = data;
      return;
    }
    for (final (index, answer) in answers.indexed) {
      final name = '${answer.kind} ${answer.key}';
      if (!saved[index]) {
        _unsettled = true;
        continue;
      }
      _refused.remove(name);
      if (answer.kind == 'page') {
        _pages.remove(answer.key);
        _toFetch.remove(answer.key);
      } else {
        _kept[name] = (answer.revision, some[index].$2);
      }
    }
  }

  static bool _wontHave(DioException error) =>
      const {400, 413, 422}.contains(error.response?.statusCode);

  Future<void> _pushPages() async {
    for (final page in [...shelf.allPages]) {
      if (_closed) return;
      final at = shelf.changedAt(page);
      if (at == null || at == _pages[page]?.at || at == _refused['page $page']) continue;
      if (_toFetch.containsKey(page)) {
        _unsettled = true; // changed there too
        continue;
      }
      try {
        await _pushPage(page);
      } on DioException catch (error) {
        if (!_wontHave(error)) rethrow;
        debugPrint('journal: page $page refused: ${error.response?.data}');
        _refused['page $page'] = at;
      }
    }
  }

  Future<void> _pushPage(String page) async {
    await shelf.written;
    final at = shelf.changedAt(page);
    final leaf = await shelf.readable(page);
    if (leaf == null) {
      // Broken here, so it isn't thrown away there.
      if (_pages.remove(page) case final had?) {
        _toFetch[page] = had.revision;
        _unsettled = true;
      }
      return;
    }
    final mine = _marked(leaf);
    final paper = jsonEncode(leaf.paper.toJson());
    final had = _pages[page];
    final marks = {...?had?.things};
    final order = mergeOrder(
      [...marks.keys],
      [...mine.keys],
      [...marks.keys],
      {
        ...mine.keys,
        for (final MapEntry(:key, :value) in marks.entries)
          if (value == _KeptPage.unknown) key,
      },
    );
    final changed = [
      for (final MapEntry(:key, value: (mark, _)) in mine.entries)
        if (marks[key] != mark) key,
    ];
    if (had != null &&
        changed.isEmpty &&
        had.paper == paper &&
        listEquals(order, [...marks.keys])) {
      had.at = at;
      return;
    }
    var revision = had?.revision ?? 0;
    do {
      // In parts, if it's a lot; what still has to come isn't on it until then.
      final things = <Json>[];
      for (var size = 0; changed.isNotEmpty && size < _atMost;) {
        final id = changed.removeAt(0);
        final (mark, thing) = mine[id]!;
        things.add(thing.toJson());
        marks[id] = mark;
        if (changed.isNotEmpty) size += jsonEncode(things.last).length;
      }
      final now = [...order.where(marks.containsKey)];
      final kept = await _server.journalPagesUpdate(
        key: page,
        body: PageWriteRequest(
          base2: revision,
          paper: leaf.paper.toJson(),
          order: now,
          things: things,
        ),
      );
      if (!kept.saved) {
        _unsettled = true;
        if (kept.missing.isNotEmpty) {
          _pages.remove(page); // the server has less than we thought: all of it again
          _toFetch[page] = kept.revision;
        } else if (!kept.removed) {
          _toFetch[page] = kept.revision;
        } else if (!shelf.inHand) {
          _tornOut(page);
          shelf.settle();
          await shelf.save();
          shelf.arrived.value++;
        }
        return;
      }
      revision = kept.revision;
      _pages[page] = _KeptPage(
        revision,
        {for (final id in now) id: marks[id]!},
        paper,
        at: changed.isEmpty ? at : null,
        pictures: _own(leaf),
      );
    } while (changed.isNotEmpty);
    _refused.remove('page $page');
  }

  // ------------------------------------------------------------------------- pictures ----

  static final _name = RegExp(r'^[A-Za-z0-9_]+$');

  /// Those that aren't from the app itself.
  static List<String> _own(Leaf leaf) => [...picturesOn(leaf).where(_name.hasMatch)];

  Set<String> get _needed => {
    for (final one in shelf.stickers) one.id,
    ...shelf.stamps,
    for (final one in shelf.papers) one.id,
    for (final one in shelf.washi) ...one.pictures,
    for (final one in shelf.layouts) ...picturesOn(Leaf(things: one.things)),
    for (final book in shelf.books) ...[?book.cover.photo, ?book.cover.source, ?book.cover.sticker],
    for (final page in _pages.values) ...page.pictures,
  }.where(_name.hasMatch).toSet();

  /// Pages as others see them. They only go there: this phone draws its own.
  Iterable<String> get _shown => [
    for (final post in shelf.posts.values)
      if (post.isShown) ...post.pictures,
  ];

  Future<void> _bringPictures() async {
    final waiting = [
      for (final id in {..._needed, ..._shown, ..._inRecordings})
        if (!_pictures.contains(id) && !_refused.containsKey('picture $id'))
          if (shelf.stickerFile(id).existsSync()) id,
    ];
    for (var from = 0; from < waiting.length && !_closed; from += 8) {
      final files = <String, (Uint8List, String)>{};
      for (final id in waiting.skip(from).take(8)) {
        try {
          files[id] = await _clean(id);
        } on Object catch (error) {
          debugPrint('journal: picture $id can’t be read: $error');
          _refused['picture $id'] = true;
        }
      }
      await _bringSome(files);
    }
  }

  Future<void> _bringSome(Map<String, (Uint8List, String)> files) async {
    if (files.isEmpty) return;
    final to = (await _server.journalPicturesCreate(
      body: PicturesRequest(
        pictures: [
          for (final MapEntry(:key, value: (bytes, type)) in files.entries)
            PictureRequest(name: key, size: bytes.length, contentType: type),
        ],
      ),
    )).pictures;
    Future<void> put(PictureAddress address) async {
      final (bytes, type) = files[address.name]!;
      await _storage.put<void>(
        address.url!,
        data: bytes,
        options: Options(contentType: type, responseType: ResponseType.plain),
      );
    }

    for (final address in to) {
      if (address.url == null) {
        _pictures.add(address.name); // it was there already
        continue;
      }
      await put(address);
      try {
        await _server.journalPicturesKeptCreate(
          body: PictureTokensRequest(tokens: [address.token!]),
        );
        _pictures.add(address.name);
      } on DioException catch (error) {
        if (!_wontHave(error)) rethrow;
        debugPrint('journal: picture ${address.name} refused: ${error.response?.data}');
        _refused['picture ${address.name}'] = true;
      }
    }
  }

  /// Pieces that are on the server, and what's seen in those that aren't yet.
  final Set<String> _recordings = {};
  final Set<String> _inRecordings = {};

  List<String> get _piecesToBring => [
    for (final key in shelf.recordedPieces())
      if (!_recordings.contains(key) && !shelf.recording.contains(key))
        if (!_refused.containsKey('recording $key')) key,
  ];

  /// How pages were made goes there too, a piece at a time; it only comes back to be played.
  Future<void> _bringRecordings() async {
    for (final key in _piecesToBring) {
      if (_closed) return;
      final file = shelf.recordingFile(key);
      if (!file.existsSync()) continue; // torn out meanwhile
      try {
        final bytes = await file.readAsBytes();
        final piece = jsonDecode(utf8.decode(gzip.decode(bytes))) as Json;
        // Also those that aren't on a page any more.
        final names = {
          for (final name in piece['pictures'] as List<Object?>? ?? const [])
            if (name is String && _name.hasMatch(name)) name,
        };
        _inRecordings
          ..clear()
          ..addAll(names);
        await _bringPictures();
        await _server.journalRecordingsUpdate(
          page: pageOfPiece(key),
          key: key,
          body: RecordingWriteRequest(
            began: (piece['began']! as num).toInt(),
            data: base64Encode(bytes),
            pictures: [...names.take(600)],
          ),
        );
        _recordings.add(key);
      } on DioException catch (error) {
        if (!_wontHave(error)) rethrow;
        debugPrint('journal: recording $key refused: ${error.response?.data}');
        _refused['recording $key'] = true;
      } on FormatException {
        _refused['recording $key'] = true; // broken off while it was written
      }
    }
  }

  bool _timed = false;

  /// How long someone was at each page is counted here and there; what was done on another
  /// phone only there.
  Future<void> _learnTimes() async {
    if (_timed || _closed) return;
    try {
      final told = await _server.journalTimesRetrieve();
      if (_closed) return;
      _timed = true;
      final all = {for (final one in told.pieces) one.key: one.seconds};
      if (all.entries.every((one) => shelf.times[one.key] == one.value)) return;
      await shelf.learnTimes(all);
      shelf.arrived.value++;
    } on DioException catch (error) {
      debugPrint('journal: times not told: ${error.message}'); // the next time
    }
  }

  /// As it may leave the phone: not larger than needed, and without a word about where or
  /// with what it was taken.
  Future<(Uint8List, String)> _clean(String id) async {
    final bytes = await shelf.stickerFile(id).readAsBytes();
    // Drawn by ourselves.
    if (id.startsWith(Post.mark)) return (bytes, isPng(bytes) ? 'image/png' : 'image/jpeg');
    if (!isPng(bytes)) return (await cleanPicture(bytes), 'image/jpeg');
    if (isPlainPng(bytes)) return (bytes, 'image/png');
    return (await cleanPicture(bytes, seeThrough: true), 'image/png');
  }

  Future<void> _fetchPictures() async {
    final waiting = [
      for (final id in _needed)
        if (_pictures.contains(id) && !shelf.stickerFile(id).existsSync()) id,
    ];
    for (var from = 0; from < waiting.length && !_closed; from += 12) {
      await _fetchSome([...waiting.skip(from).take(12)]);
      if (!_closed) shelf.arrived.value++;
    }
  }

  /// How long a picture stays on the phone after it came.
  static const _keepsFor = Duration(days: 1);
  bool _cleared = false;

  /// Photos that are on no page any more only take room on the phone: once each time the app
  /// starts they go, if the server has them. How a page was made still shows them, from there.
  Future<void> _clear() async {
    if (_cleared || _closed || _unsettled || _behind || shelf.inHand) return;
    await shelf.written;
    // Only when it's certain what's on every page.
    bool known(String page) => switch (shelf.changedAt(page)) {
      final at? => _pages[page]?.at == at,
      null => true,
    };
    if (shelf.anew || !shelf.allPages.every(known)) return;
    _cleared = true;
    final needed = _needed;
    final before = DateTime.now().subtract(_keepsFor);
    for (final id in [..._pictures]) {
      if (needed.contains(id) || id.startsWith(Post.mark)) continue;
      final file = shelf.stickerFile(id);
      try {
        if (file.existsSync() && file.lastModifiedSync().isBefore(before)) file.deleteSync();
      } on FileSystemException catch (error) {
        debugPrint('journal: picture $id stays: $error');
      }
    }
  }

  Future<void> _fetchSome(List<String> names) async {
    final found = await _server.journalPicturesRetrieve(names: names.join(','));
    for (final one in found.pictures) {
      if (_closed) return;
      final got = await _storage.get<List<int>>(
        one.url,
        options: Options(responseType: ResponseType.bytes),
      );
      if (got.data?.length != one.size) continue;
      final fresh = File('${shelf.stickerFile(one.name).path}.new');
      await fresh.writeAsBytes(got.data!, flush: true);
      await fresh.rename(shelf.stickerFile(one.name).path);
    }
  }

  final Map<String, Future<bool>> _coming = {};

  /// One picture that's needed right now.
  Future<bool> bring(String id) => _coming[id] ??= () async {
    try {
      if (!_name.hasMatch(id)) return false;
      await _fetchSome([id]);
      return shelf.stickerFile(id).existsSync();
    } on Object {
      return false;
    } finally {
      unawaited(_coming.remove(id));
    }
  }();
}

bool isPng(Uint8List bytes) =>
    bytes.length > 24 && listEquals(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);

/// Whether a PNG is small enough, and nothing but a picture (see `png_shape` on the server).
bool isPlainPng(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  if (math.max(data.getUint32(16), data.getUint32(20)) > 2400) return false;
  for (var at = 8; at + 8 <= bytes.length;) {
    final kind = String.fromCharCodes(bytes, at + 4, at + 8);
    if (kind == 'IDAT') return true;
    if (const {'eXIf', 'tEXt', 'zTXt', 'iTXt'}.contains(kind)) return false;
    at += 12 + data.getUint32(at);
  }
  return false;
}
