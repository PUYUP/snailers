import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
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
        Page,
        PageWriteRequest,
        PictureAddress,
        PictureFile,
        PictureRequest,
        PictureTokensRequest,
        PicturesRequest,
        RecordingWriteRequest;

import '../../core/network/photo_upload.dart';
import 'hand.dart';
import 'merge.dart';
import 'planner.dart' show Plans;
import 'recording.dart';
import 'shelf.dart';
import 'things.dart';
import 'thumbs.dart' show picturesOn;
import '../../core/json.dart';

/// What the server had of a page the last time, thing by thing.
class _KeptPage {
  _KeptPage(this._revision, this.things, this.paper, {this._at, this.pictures = const []});

  factory _KeptPage.fromJson(Json json) => _KeptPage(
    json['r']! as int,
    (json['things']! as Json).cast<String, String>(),
    json['paper']! as String,
    at: json['at'] as int?,
    pictures: [...(json['pictures']! as List<Object?>).cast<String>()],
  );

  int get revision => _revision;
  int _revision;
  set revision(int now) {
    _revision = now;
    _text = null;
  }

  /// The mark of each thing, from the lowest to the topmost. [unknown] for one that only a
  /// newer app can read: it stays where it is.
  final Map<String, String> things;
  final String paper;
  final List<String> pictures;

  /// When the file was written that this is about; null: to be looked at.
  int? get at => _at;
  int? _at;
  set at(int? now) {
    _at = now;
    _text = null;
  }

  static const unknown = '?';
  late final bool isStrange = things.containsValue(unknown);

  /// As it's written down.
  String get text => _text ??= jsonEncode({
    'r': revision,
    'things': things,
    'paper': paper,
    'at': ?at,
    'pictures': pictures,
  });
  String? _text;
}

/// What's in the file of a [JournalKeeper]. It can be a few megabytes: read aside.
class _KeptFile {
  const _KeptFile(this.json, this.kept, this.pages);

  factory _KeptFile.read(String path) {
    final json = jsonOf(File(path).readAsBytesSync()) as Json;
    final kept = <String, (int, String?)>{};
    for (final MapEntry(:key, :value) in (json.remove('kept')! as Json).entries) {
      final [revision, data] = value! as List<Object?>;
      kept[key] = (revision! as int, data == null ? null : jsonEncode(data));
    }
    return _KeptFile(json, kept, {
      for (final MapEntry(:key, :value) in (json.remove('pages')! as Json).entries)
        key: _KeptPage.fromJson(value! as Json),
    });
  }

  /// All the rest of it.
  final Json json;
  final Map<String, (int, String?)> kept;
  final Map<String, _KeptPage> pages;
}

/// Keeps a [Shelf] and the database of the server the same: everything goes there by itself,
/// each thing on a page too, and only what has changed since the last time (`kept.json` is
/// what the server had then). First what's new there is taken in, then what's new here goes
/// out; what was changed on both is brought together, thing by thing.
///
/// A shelf can have hundreds of pages with thousands of pictures. So a round of it looks at
/// what changed and nothing else, pages come many at a time, and photos of pages nobody has
/// touched for long only when somebody looks at them. One thing that can't be brought never
/// holds up the others.
class JournalKeeper {
  JournalKeeper(this.shelf, this._server, this._storage) {
    shelf
      ..onMissing = bring
      ..onComing = _fetchNow;
  }

  final Shelf shelf;
  final JournalClient _server;

  /// For the pictures: without our sign-in, the address itself is the key.
  final Dio _storage;

  /// To raise when the app learns of another kind of thing: pages with something it didn't
  /// know are fetched again then.
  static const _knows = 1;
  static const _atOnce = 100, _atMost = 3 << 20;
  static const _pagesAtOnce = 20, _namesAtOnce = 40;

  int _revision = 0;

  /// Of everything but pages, by `kind id`: its revision and what it was, null for gone.
  final Map<String, (int, String?)> _kept = {};
  final Map<String, _KeptPage> _pages = {};

  /// Pages that are newer on the server, to fetch, with their revision there. Those of a book
  /// that isn't here yet wait for it.
  final Map<String, int> _toFetch = {};
  bool get _behind => _toFetch.keys.any(shelf.allPages.toSet().contains);

  /// Pages this app can't make anything of: not asked for again until it's started anew.
  final Set<String> _unreadable = {};

  /// Pictures that are on the server.
  final Set<String> _pictures = {};

  /// What the server won't have, as it was then: not sent again until it's another.
  final Map<String, Object?> _refused = {};

  /// Something didn't get there or here this time, though it could: to try again soon.
  bool get left => _left;
  bool _left = false;

  bool _closed = false;

  /// Something changed on both sides while a page was in hand: to be settled after that.
  bool _unsettled = false;

  /// Everything the server told is taken in.
  bool _caughtUp = false;

  /// No longer: the account was left.
  void close() {
    _closed = true;
    if (shelf.onMissing == bring) shelf.onMissing = null;
    if (shelf.onComing == _fetchNow) shelf.onComing = null;
  }

  // -------------------------------------------------------------- what the server had ----

  Future<void>? _reading;
  Future<void> _read() => _reading ??= _readFile();

  Future<void> _readFile() async {
    // The shelf couldn't be read: what's missing on it wasn't thrown away.
    if (shelf.anew) return;
    try {
      final path = shelf.keptFile.path;
      final file = await shelf.keptFile.length() > 100000
          ? await Isolate.run(() => _KeptFile.read(path))
          : _KeptFile.read(path);
      final json = file.json;
      _revision = json['revision']! as int;
      _kept.addAll(file.kept);
      _pages.addAll(file.pages);
      _toFetch.addAll((json['fetch']! as Json).cast());
      _pictures.addAll((json['pictures']! as List<Object?>).cast());
      _recordings.addAll((json['recordings'] as List<Object?>? ?? const []).cast());
      _healed = json['healed'] == true;
      if (json['knows'] != _knows) {
        for (final MapEntry(:key, :value) in _pages.entries) {
          if (value.isStrange) _toFetch[key] = value.revision;
        }
      }
    } on Object {
      _forget();
    }
    _tellPages();
  }

  /// The furthest the server has been, by all it told us.
  int get _seen => [
    _revision,
    for (final (revision, _) in _kept.values) revision,
    for (final page in _pages.values) page.revision,
  ].reduce(math.max);

  void _forget() {
    _revision = 0;
    _healed = true;
    _kept.clear();
    _pages.clear();
    _toFetch.clear();
    _pictures.clear();
    _recordings.clear();
  }

  String? _written;

  Future<void> _write() async {
    final text = StringBuffer('{"knows":$_knows,"healed":$_healed,"revision":$_revision,"kept":{')
      ..writeAll([
        for (final MapEntry(:key, value: (revision, data)) in _kept.entries)
          '${jsonEncode(key)}:[$revision,$data]',
      ], ',')
      ..write('},"pages":{')
      ..writeAll([
        for (final MapEntry(:key, :value) in _pages.entries) '${jsonEncode(key)}:${value.text}',
      ], ',')
      ..write('},"fetch":${jsonEncode(_toFetch)}')
      ..write(',"pictures":${jsonEncode([..._pictures])}')
      ..write(',"recordings":${jsonEncode([..._recordings])}}');
    final now = '$text';
    if (now == _written) return;
    final fresh = File('${shelf.keptFile.path}.new');
    await fresh.writeAsString(now, flush: true);
    await fresh.rename(shelf.keptFile.path);
    _written = now;
  }

  /// Which pages still have to come, and which have something on them that this app can't show.
  void _tellPages() {
    final all = shelf.allPages.toSet();
    shelf
      ..coming = {
        for (final page in _toFetch.keys)
          if (all.contains(page) && shelf.changedAt(page) == null) page,
      }
      ..strange = {
        for (final MapEntry(:key, :value) in _pages.entries)
          if (value.isStrange) key,
      };
  }

  bool _news = false;
  DateTime _rang = DateTime(0);

  /// Tells the app that something came. Not at every single thing: it draws anew each time.
  void _ring({bool last = false}) {
    if (_closed || !_news) return;
    final now = DateTime.now();
    if (!last && now.difference(_rang) < const Duration(milliseconds: 700)) return;
    _news = false;
    _rang = now;
    shelf.arrived.value++;
  }

  /// What only this phone has so far, by its kind and its name as in [Shelf.told]: what was made,
  /// changed or thrown away here, and what has a picture that isn't there yet.
  Future<Set<String>> unsent() async {
    await _read();
    await shelf.lookAtPages();
    final now = shelf.told, pages = shelf.allPages.toSet();
    bool lacks(String? picture) =>
        picture != null &&
        _name.hasMatch(picture) &&
        !_pictures.contains(picture) &&
        shelf.has(picture);
    return {
      for (final MapEntry(:key, :value) in now.entries)
        if (_kept[key]?.$2 != value) key,
      for (final MapEntry(:key, value: (_, data)) in _kept.entries)
        if (data != null && !now.containsKey(key)) key,
      for (final page in pages)
        if (shelf.changedAt(page) case final at? when at != _pages[page]?.at) 'page $page',
      for (final MapEntry(:key, :value) in _pages.entries)
        if (shelf.burnt.contains(key) || value.pictures.any(lacks)) 'page $key',
      for (final one in shelf.stickers)
        if (lacks(one.id)) 'sticker ${one.id}',
      for (final id in shelf.stamps)
        if (lacks(id)) 'stamp $id',
      for (final one in shelf.papers)
        if (lacks(one.picture)) 'paper ${one.id}',
      for (final one in shelf.washi)
        if (one.pictures.any(lacks)) 'washi ${one.id}',
      for (final book in shelf.books)
        if ([book.cover.photo, book.cover.source, book.cover.sticker].any(lacks)) 'book ${book.id}',
    };
  }

  // ------------------------------------------------------------------------- one round ----

  /// Whether all is the same on both sides afterwards. Throws when the server can't be
  /// reached; what was done until then counts.
  Future<bool> run() async {
    await _read();
    _left = false;
    _misses = 0;
    _skipped.clear();
    try {
      for (var round = 0; round < 6 && !_closed; round++) {
        await _pull();
        // What's planned came, and the pages it's on: they're set out with it.
        if (!_closed && await shelf.renewStale()) _news = true;
        if (!_healed) await _heal();
        _unsettled = false;
        await _pushThings();
        await _pushPages();
        await _findLost();
        // Changed on both: once more, unless a page is in hand.
        if (!_unsettled || shelf.inHand) break;
      }
      if (shelf.anew && !_closed) {
        await shelf.save();
        shelf.anew = false;
      }
      await _write();
      _noLine = null;
      await _bringPictures({..._needed, ..._shown});
      await _bringRecordings();
      await _learnTimes();
      await _fetchPictures();
      await _clear();
    } finally {
      _ring(last: true);
      if (!_closed) await _write();
    }
    return !_closed && !_left && !_unsettled && !_behind && _refused.isEmpty;
  }

  // ------------------------------------------------------------------------ taking in ----

  Future<void> _pull() async {
    var changed = false;
    _caughtUp = false;
    for (var more = true; more && !_closed && !shelf.inHand;) {
      final news = await _server.journalChangesRetrieve(after: _revision);
      if (news.revision < _seen) {
        // Another server than before, or an empty one: it gets everything anew.
        _forget();
        continue;
      }
      // Someone took a page in hand meanwhile: later.
      if (_closed || shelf.inHand) break;
      for (final change in news.changes) {
        changed |= _take(change);
      }
      _revision = news.revision;
      more = news.more;
      _caughtUp = !more;
    }
    if (_closed) return;
    if (_kept.entries.any((one) => one.key.startsWith('book ') && one.value.$2 != null)) {
      final before = shelf.books.length;
      shelf.dropUntouched();
      changed |= shelf.books.length != before;
    }
    // Not before all planners are here.
    if (_caughtUp) changed |= shelf.plans.share();
    _tellPages();
    if (changed) {
      shelf
        ..tidy()
        ..settle();
      await shelf.save();
      _news = true;
      _ring(last: true);
    }
    await _fetchPages();
  }

  static const _kinds = {
    'book',
    'sticker',
    'stamp',
    'washi',
    'paper',
    'layout',
    'palette',
    'tags',
    'post',
    'label',
    'recall',
    'roll',
    ...Plans.kinds,
  };

  static Json? _data(String? text) => text == null ? null : jsonDecode(text) as Json;

  /// Whether that did something to the shelf.
  bool _take(Change change) {
    if (change.kind == 'picture') {
      change.removed ? _pictures.remove(change.key) : _pictures.add(change.key);
      _broken.remove(change.key);
      return false;
    }
    if (change.kind == 'page') return _takePage(change);
    if (!_kinds.contains(change.kind)) return false; // of a newer app
    final name = '${change.kind} ${change.key}';
    final (revision, base) = _kept[name] ?? (-1, null);
    if (revision == change.revision) return false; // our own
    final String? theirs;
    try {
      theirs = change.removed ? null : KeptShelf.asKept(change.kind, change.key, change.data);
    } on Object catch (error) {
      debugPrint('journal: can’t read $name: $error');
      return false;
    }
    final mine = shelf.tell(change.kind, change.key);
    _kept[name] = (change.revision, theirs);
    if (mine == theirs) return false;
    var now = _data(theirs);
    if (mine != base) {
      final here = _data(mine);
      now = mergeData(change.kind, base: _data(base), mine: here, theirs: now);
      if (same(now, here)) return false;
    }
    shelf.take(change.kind, change.key, now);
    return true;
  }

  bool _takePage(Change change) {
    final page = change.key;
    if (!change.removed) {
      if (_pages[page]?.revision != change.revision) _toFetch[page] = change.revision;
      _unreadable.remove(page);
      return false;
    }
    _tornOut(page);
    return true;
  }

  void _tornOut(String page) {
    _pages.remove(page);
    _toFetch.remove(page);
    // Not one of its pages on the server either: that's no news about the book.
    for (final MapEntry(:key, value: (revision, data)) in _kept.entries.toList()) {
      if (data == null || !key.startsWith('book ') || !data.contains('"$page"')) continue;
      final book = _data(data)!;
      (book['pages'] as List<Object?>?)?.remove(page);
      _kept[key] = (revision, jsonEncode(book));
    }
    shelf.dropPage(page);
  }

  /// Those changed last come first: they're the ones somebody opens.
  Future<void> _fetchPages() async {
    final all = shelf.allPages.toSet();
    for (final page in [..._toFetch.keys]) {
      // Torn out here, and that still has to be told; or its book comes later.
      if (all.contains(page)) continue;
      if (_pages[page] case final known?) known.revision = _toFetch.remove(page)!;
    }
    while (!_closed && !shelf.inHand) {
      final waiting = [
        for (final one in _toFetch.entries)
          if (all.contains(one.key) && !_unreadable.contains(one.key)) one,
      ]..sort((a, b) => b.value.compareTo(a.value));
      if (waiting.isEmpty) break;
      final got = await _server.journalPagesMany(
        keys: [for (final one in waiting.take(_pagesAtOnce)) one.key].join(','),
      );
      if (got.pages.isEmpty && got.missing.isEmpty) break;
      got.missing.forEach(_toFetch.remove); // nothing on them yet
      var written = false;
      for (final page in got.pages) {
        written |= await _takeFetched(page);
        if (_closed || shelf.inHand) break;
      }
      _tellPages();
      if (written) {
        await shelf.save();
        _news = true;
        _ring();
      }
    }
    _ring(last: true);
  }

  /// One that somebody opens while it's still to come.
  Future<void> _fetchNow(String page) async {
    if (_closed || !_toFetch.containsKey(page)) return;
    try {
      final got = await _server.journalPagesMany(keys: page);
      got.missing.forEach(_toFetch.remove);
      for (final one in got.pages) {
        if (await _takeFetched(one, alone: true)) await shelf.save();
      }
      _tellPages();
    } on Object catch (error) {
      debugPrint('journal: page $page doesn’t come: $error'); // with the others, then
    }
  }

  /// Puts [got] on the shelf, together with what was done to it here. Whether it's another page
  /// now. [alone]: the others that are in hand don't matter.
  Future<bool> _takeFetched(Page got, {bool alone = false}) async {
    final page = got.key;
    if (_pages[page]?.revision == got.revision) {
      _toFetch.remove(page);
      return false;
    }
    final Leaf leaf;
    try {
      leaf = Leaf.fromJson({'paper': got.paper, 'things': got.things});
    } on Object catch (error) {
      debugPrint('journal: can’t read page $page: $error');
      _unreadable.add(page);
      return false;
    }
    final theirs = _marked(leaf);
    final marks = <String, String>{
      for (final one in got.things) '${one['id']}': theirs[one['id']]?.$1 ?? _KeptPage.unknown,
    };
    final paper = jsonEncode(leaf.paper.toJson());
    while (true) {
      final times = shelf.timesWritten(page);
      final here = await shelf.readable(page);
      if (_closed || (alone ? shelf.holds(page) : shelf.inHand)) return false;
      if (!shelf.allPages.contains(page)) return false;
      if (shelf.timesWritten(page) != times) continue;
      final merged = here == null
          ? leaf
          : _merge(_pages[page], here, leaf, theirs: theirs, marks: marks, paper: paper);
      final text = merged.text;
      final other = text != here?.text;
      // First the page itself: if that fails, it's still one to fetch.
      if (other) await shelf.write(page, merged);
      if (_closed) return false;
      _pages[page] = _KeptPage(
        got.revision,
        marks,
        paper,
        pictures: _own(leaf),
        // Exactly what's there: nothing to look for.
        at: text == leaf.text ? shelf.changedAt(page) : null,
      );
      if ((_toFetch[page] ?? 0) <= got.revision) _toFetch.remove(page);
      return other;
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
    for (final thing in leaf.things) thing.id: (_markOf(thing), thing),
  };

  /// A thing never changes in place, so that's worked out once for each.
  static String _markOf(Thing thing) => _marks[thing] ??= base64Url.encode(
    sha1.convert(utf8.encode(textOf(thing))).bytes.sublist(0, 9),
  );
  static final _marks = Expando<String>();

  // ------------------------------------------------------------------------- bringing ----

  /// Pages in no journal at all, and not thrown away for good either.
  Future<void> _findLost() async {
    if (_closed || !_caughtUp || _unsettled || shelf.inHand) return;
    final here = {...shelf.allPages, ...shelf.burnt};
    final lost = [
      for (final page in _pages.keys)
        if (!here.contains(page) &&
            !page.startsWith(Book.frontMark) &&
            !page.startsWith(patternMark))
          page,
    ];
    if (lost.isEmpty) return;
    lost.forEach(shelf.rescue);
    await shelf.save();
    _news = true;
    _unsettled = true; // that has to be told as well
  }

  Future<void> _pushThings() async {
    if (_closed) return;
    final now = shelf.told;
    if (_caughtUp) {
      // Those it never had.
      shelf.burnt.removeWhere((page) => !_pages.containsKey(page) && !_toFetch.containsKey(page));
    }
    final changes = <(KeepRequest, String?)>[
      for (final MapEntry(:key, :value) in now.entries)
        if (_kept[key]?.$2 != value && _refused[key] != value && Hands.whole(_data(value)!) != null)
          (_change(key, _kept[key]?.$1 ?? 0, value), value),
      for (final MapEntry(:key, value: (revision, data)) in _kept.entries)
        if (data != null && !now.containsKey(key)) (_change(key, revision, null), null),
      for (final page in shelf.burnt)
        if (_pages[page]?.revision ?? _toFetch[page] case final revision?)
          (_change('page $page', revision, null), null),
    ];
    for (var from = 0; from < changes.length && !_closed;) {
      var (to, size) = (from, 0);
      while (to < math.min(changes.length, from + _atOnce) && size < _atMost) {
        size += changes[to++].$2?.length ?? 0;
      }
      await _keep(changes.sublist(from, to));
      from = to;
    }
    await shelf.save();
  }

  static KeepRequest _change(String name, int base, String? data) {
    final space = name.indexOf(' ');
    return KeepRequest(
      kind: name.substring(0, space),
      key: name.substring(space + 1),
      base2: base,
      removed: data == null,
      data: data == null ? const {} : Hands.whole(_data(data)!)!,
    );
  }

  Future<void> _keep(List<(KeepRequest, String?)> some) async {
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
        final half = some.length ~/ 2;
        await _keep(some.sublist(0, half));
        await _keep(some.sublist(half));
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
        shelf.burnt.remove(answer.key);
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
    await shelf.lookAtPages();
    for (final page in [...shelf.allPages]) {
      if (_closed) return;
      final at = shelf.changedAt(page);
      if (at == null || at == _pages[page]?.at || at == _refused['page $page']) continue;
      if (_toFetch.containsKey(page)) {
        // Changed there too. One that this app can't read is left as it is there.
        _unsettled |= !_unreadable.contains(page);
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
    var sent = 0;
    do {
      // In parts, if it's a lot; what still has to come isn't on it until then.
      final things = <Json>[];
      for (var size = 0; sent < changed.length && size < _atMost; sent++) {
        final (mark, thing) = mine[changed[sent]]!;
        things.add(thing.toJson());
        marks[thing.id] = mark;
        size += textOf(thing).length;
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
          _news = true;
        }
        return;
      }
      revision = kept.revision;
      _pages[page] = _KeptPage(
        revision,
        {for (final id in now) id: marks[id]!},
        paper,
        at: sent == changed.length ? at : null,
        pictures: _own(leaf),
      );
    } while (sent < changed.length);
    _refused.remove('page $page');
  }

  // ------------------------------------------------------------------------- pictures ----

  static final _name = RegExp(r'^[A-Za-z0-9_]+$');

  /// Those that aren't from the app itself.
  static List<String> _own(Leaf leaf) => [...picturesOn(leaf).where(_name.hasMatch)];

  /// Pictures that are chosen from, and those on the covers.
  Set<String> get _collected => {
    for (final one in shelf.stickers) one.id,
    ...shelf.stamps,
    for (final one in shelf.papers) one.picture,
    for (final one in shelf.washi) ...one.pictures,
    ...shelf.plans.facePictures,
    for (final one in shelf.layouts) ...picturesOn(Leaf(things: one.things)),
    for (final book in shelf.books) ...[?book.cover.photo, ?book.cover.source, ?book.cover.sticker],
  }.where(_name.hasMatch).toSet();

  Set<String> get _needed => {..._collected, for (final page in _pages.values) ...page.pictures};

  /// Those that come by themselves: a phone that's new doesn't get the photos of years at
  /// once. The others come when somebody looks at their page.
  Set<String> get _soon => {
    ..._collected,
    for (final page in ([
      ..._pages.values,
    ]..sort((a, b) => b.revision.compareTo(a.revision))).take(60))
      ...page.pictures,
  };

  /// Pages as others see them. They only go there: this phone draws its own.
  Iterable<String> get _shown => [
    for (final post in shelf.posts.values)
      if (post.isShown) ...post.pictures,
  ];

  /// How many times in a row the storage couldn't be reached.
  int _misses = 0;

  /// Those that didn't get there this time.
  final Set<String> _skipped = {};

  /// One picture that doesn't get through doesn't hold up the others; when it's the connection,
  /// there's no use in going on.
  Future<bool> _try(String id, Future<void> Function() work) async {
    try {
      await work();
      _misses = 0;
      return true;
    } on DioException catch (error) {
      debugPrint('journal: picture $id: ${error.response?.statusCode ?? error.type}');
      if (error.response == null && ++_misses >= 3) rethrow;
      return false;
    }
  }

  Future<void> _bringPictures(Iterable<String> names) async {
    final waiting = [
      for (final id in names)
        if (!_pictures.contains(id) && !_skipped.contains(id))
          if (!_refused.containsKey('picture $id') && shelf.has(id)) id,
    ];
    for (var from = 0; from < waiting.length && !_closed; from += 8) {
      final files = <String, (Uint8List, String)>{};
      for (final id in waiting.skip(from).take(8)) {
        try {
          files[id] = await _clean(id);
        } on PathNotFoundException {
          await shelf.dropPicture(id); // thrown away meanwhile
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

    final there = <String, String>{};
    try {
      await _several(to, 3, (address) async {
        if (address.url == null) {
          _pictures.add(address.name); // it was there already
        } else if (await _try(address.name, () => put(address))) {
          there[address.token!] = address.name;
        } else {
          _skipped.add(address.name);
          _left = true;
        }
      });
    } finally {
      await _claim(there);
    }
  }

  /// Says that they're there, by the token each got.
  Future<void> _claim(Map<String, String> names) async {
    if (names.isEmpty) return;
    try {
      await _server.journalPicturesKeptCreate(body: PictureTokensRequest(tokens: [...names.keys]));
      _pictures.addAll(names.values);
    } on DioException catch (error) {
      if (!_wontHave(error)) rethrow;
      if (names.length > 1) {
        for (final MapEntry(:key, :value) in names.entries) {
          await _claim({key: value});
        }
        return;
      }
      debugPrint('journal: picture ${names.values.single} refused: ${error.response?.data}');
      _refused['picture ${names.values.single}'] = true;
    }
  }

  /// Papers whose picture was changed by an app that kept the name it had: the server and other
  /// phones still have the one from before under it. It gets a name of its own.
  bool _healed = true;
  Future<void> _heal() async {
    final all = [
      for (final one in shelf.papers)
        if (one.picture == one.id && _pictures.contains(one.id) && shelf.has(one.id)) one.id,
    ];
    for (var from = 0; from < all.length; from += _namesAtOnce) {
      final found = await _server.journalPicturesRetrieve(
        names: all.skip(from).take(_namesAtOnce).join(','),
      );
      for (final PictureFile(:name, :size) in found.pictures) {
        if (_closed) return;
        try {
          final bytes = await shelf.stickerFile(name).readAsBytes();
          if (bytes.length == size || (await _clean(name)).$1.length == size) continue;
          final paper = shelf.papers.where((one) => one.id == name).firstOrNull;
          if (paper == null || paper.picture != name) continue;
          await shelf.keepPaper(
            PhotoPaper(
              id: name,
              picture: 'paper_${freshId()}',
              average: paper.average,
              strength: paper.strength,
            ),
            png: bytes,
          );
          _news = true;
        } on Object catch (error) {
          debugPrint('journal: paper $name stays as it is: $error');
        }
      }
    }
    _healed = true;
  }

  /// Pieces that are on the server.
  final Set<String> _recordings = {};

  List<String> get _piecesToBring => [
    for (final key in shelf.recordedPieces())
      if (!_recordings.contains(key) && !shelf.recording.contains(key))
        if (!_refused.containsKey('recording $key')) key,
  ];

  /// How pages were made goes there too, a piece at a time; it only comes back to be played.
  Future<void> _bringRecordings() async {
    for (final key in _piecesToBring) {
      if (_closed) return;
      final path = shelf.recordingFile(key).path;
      try {
        final (:data, :began, :pictures) = await Isolate.run(() => _pieceIn(path));
        // Also those that aren't on a page any more.
        final names = [...pictures.where(_name.hasMatch).toSet().take(600)];
        await _bringPictures(names);
        // They'd never come after it.
        if (names.any(_skipped.contains)) continue;
        await _server.journalRecordingsUpdate(
          page: pageOfPiece(key),
          key: key,
          body: RecordingWriteRequest(began: began, data: data, pictures: names),
        );
        _recordings.add(key);
      } on DioException catch (error) {
        if (!_wontHave(error)) rethrow;
        debugPrint('journal: recording $key refused: ${error.response?.data}');
        _refused['recording $key'] = true;
      } on PathNotFoundException {
        continue; // torn out meanwhile
      } on Object catch (error) {
        debugPrint('journal: recording $key can’t be read: $error');
        _refused['recording $key'] = true; // broken off while it was written
      }
    }
  }

  static ({String data, int began, List<String> pictures}) _pieceIn(String path) {
    final bytes = File(path).readAsBytesSync();
    final piece = jsonOf(gzip.decode(bytes)) as Json;
    return (
      data: base64Encode(bytes),
      began: (piece['began']! as num).toInt(),
      pictures: [...(piece['pictures'] as List<Object?>? ?? const []).whereType<String>()],
    );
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
      _news = true;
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

  // ------------------------------------------------------------------ pictures from there ----

  /// Pictures that are on their way right now.
  final Map<String, Completer<bool>> _coming = {};

  /// Those that somebody wanted to see and that didn't come: they're not forgotten.
  final Set<String> _wanted = {};

  /// Those that aren't what the server says they are.
  final Set<String> _broken = {};

  Future<void> _fetchPictures() async {
    _wanted.removeWhere(shelf.has);
    final waiting = [
      for (final id in {..._wanted, ..._soon})
        if (_pictures.contains(id) && !_broken.contains(id) && !shelf.has(id)) id,
    ];
    for (var from = 0; from < waiting.length && !_closed; from += _namesAtOnce) {
      await _fetchSome({
        for (final id in waiting.skip(from).take(_namesAtOnce))
          if (!_coming.containsKey(id)) id: Completer(),
      });
    }
  }

  /// Gets those that [asked] names, and tells each when it's there or won't be.
  Future<void> _fetchSome(Map<String, Completer<bool>> asked) async {
    if (asked.isEmpty) return;
    _coming.addAll(asked);
    void done(String id, {required bool here}) => _coming.remove(id)?.complete(here);
    try {
      final found = await _server.journalPicturesRetrieve(names: asked.keys.join(','));
      await _several(found.pictures, 4, (one) async {
        if (_closed) return;
        await _try(one.name, () => _download(one));
        final here = shelf.has(one.name);
        if (!here && !_broken.contains(one.name)) _left = true;
        done(one.name, here: here);
        _news |= here;
        _ring();
      });
    } finally {
      for (final id in asked.keys) {
        done(id, here: shelf.has(id));
      }
    }
  }

  Future<void> _download(PictureFile one) async {
    try {
      final got = await _storage.get<List<int>>(
        one.url,
        options: Options(responseType: ResponseType.bytes),
      );
      if (got.data?.length == one.size) return await shelf.keepPicture(one.name, got.data!);
      _broken.add(one.name);
    } on DioException catch (error) {
      if (const {403, 404, 410}.contains(error.response?.statusCode)) _broken.add(one.name);
      rethrow;
    }
  }

  final Map<String, Completer<bool>> _asked = {};

  /// Until when there's no use in asking: the server couldn't be reached.
  DateTime? _noLine;

  /// One picture that's needed right now. Those of a page are asked for together.
  Future<bool> bring(String id) {
    if (shelf.has(id)) return Future.value(true);
    if (_closed || _broken.contains(id) || !_name.hasMatch(id)) return Future.value(false);
    if (_coming[id] case final coming?) return coming.future;
    if (_noLine?.isAfter(DateTime.now()) ?? false) {
      _wanted.add(id);
      return Future.value(false);
    }
    if (_asked.isEmpty) scheduleMicrotask(_bringAsked);
    return (_asked[id] ??= Completer()).future;
  }

  Future<void> _bringAsked() async {
    final asked = [..._asked.entries];
    _asked.clear();
    final began = DateTime.now();
    var line = true;
    for (var from = 0; from < asked.length; from += _namesAtOnce) {
      final some = Map.fromEntries(asked.skip(from).take(_namesAtOnce));
      try {
        if (!line) throw const SocketException('not now');
        // Somebody else may be getting it by now.
        for (final id in [...some.keys]) {
          if (_coming[id] case final coming?) some.remove(id)!.complete(coming.future);
        }
        await _fetchSome(some);
      } on Object catch (error) {
        debugPrint('journal: pictures don’t come: $error');
        line = false;
        _noLine = DateTime.now().add(const Duration(seconds: 20));
        for (final one in some.values) {
          if (!one.isCompleted) one.complete(false);
        }
      }
      _wanted.addAll(some.keys.where((id) => !shelf.has(id) && !_broken.contains(id)));
    }
    // Whoever asked has drawn without them by now.
    if (DateTime.now().difference(began) > const Duration(seconds: 10)) _ring(last: true);
  }

  // ------------------------------------------------------------------------- clearing ----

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
    // What others saw of pages before they changed isn't on the server for long.
    final shown = _shown.toSet();
    _pictures.removeWhere((id) => id.startsWith(Post.mark) && !shown.contains(id));
    for (final id in [..._pictures]) {
      if (needed.contains(id) || shown.contains(id) || !shelf.has(id)) continue;
      try {
        final file = await shelf.stickerFile(id).stat();
        if (_closed || shelf.inHand) return;
        if (file.modified.isBefore(before)) await shelf.dropPicture(id);
      } on FileSystemException catch (error) {
        debugPrint('journal: picture $id stays: $error');
      }
    }
  }
}

/// Does [work] for each of [all], [atOnce] at the same time. When one of them throws, that comes
/// out after those that were going on are done.
Future<void> _several<T>(Iterable<T> all, int atOnce, Future<void> Function(T one) work) async {
  final left = all.iterator;
  Future<void> some() async {
    while (left.moveNext()) {
      await work(left.current);
    }
  }

  await Future.wait([for (var i = 0; i < atOnce; i++) some()]);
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
