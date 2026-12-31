import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:snailog_api/api_v1.dart';

import '../../i18n/dates.dart' show clockTime, weekdayNames;
import '../../i18n/tr.dart';
import '../book/book_file.dart';
import '../book/book_maker.dart' show packPage;
import '../canvas/journal_pdf.dart' show JournalPrint;
import '../canvas/planner.dart';
import '../canvas/shelf.dart';
import '../canvas/things.dart';
import 'sheets.dart';
import 'zip.dart';

/// What's being gathered.
enum Gathering { lists, photos, pages }

/// How far that is: [at] of [of], and [part] of the whole.
typedef Gathered = ({Gathering what, int at, int of, double part});

/// Everything someone keeps in the app, put into one ZIP here on the phone: their lists as
/// spreadsheets and their photos from the server, and their digital journals as pictures.
///
/// It's written as it comes, so it never has to be in memory. When the connection is lost,
/// [run] goes on from there the next time.
class Everything {
  Everything({
    required this.ask,
    required this.photo,
    required this.open,
    required this.onGathered,
    this.journals,
    this.patience = const [Duration(seconds: 1), Duration(seconds: 4)],
  });

  /// The next part of what the server has.
  final Future<ExportPart> Function(String? after) ask;
  final Future<Uint8List> Function(String url) photo;
  final Future<BookFile> Function(String name) open;
  final void Function(Gathered so) onGathered;

  /// Null when this app has no digital journal.
  final Future<Shelf> Function()? journals;

  /// How long to wait before a photo is tried once more.
  final List<Duration> patience;

  static final _today = DateTime.now().toIso8601String().substring(0, 10);
  static String get name => 'snailog-$_today.zip';

  BookFile? _file;
  late StoredZip _zip;
  Shelf? _shelf;
  final Map<String, Sheet> _sheets = {};

  /// What's in the ZIP, or can't be had any more.
  final Set<String> _have = {};

  /// What isn't there, or not all of it.
  final List<String> missing = [];

  String? _after;
  bool _all = false;
  bool _stopped = false;

  int _rows = 0, _rowsInAll = 0;

  /// The photos are the last of the rows.
  int _photos = 0;
  int _pages = 0, _pagesInAll = 0;

  double _part(int rows, int pages) => (rows + pages) / (_rowsInAll + _pagesInAll + 1);

  /// Null when it was stopped.
  Future<XFile?> run() async {
    try {
      final shelf = _shelf ??= await journals?.call();
      _pagesInAll = shelf == null
          ? 0
          : [for (final book in shelf.books) book.pages.length + 1]
                .fold(0, (all, one) => all + one);
      if (_file == null && !_stopped) {
        final file = _file = await open(name);
        _zip = StoredZip(file.add);
      }
      while (!_all && !_stopped) {
        await _next();
      }
      if (shelf != null) {
        await _journals(shelf);
        _planned(shelf);
        await _made(shelf);
      }
      for (final sheet in _sheets.values) {
        if (sheet.length > 0) await _put('${sheet.table}.csv', sheet.bytes);
      }
      await _put('README.txt', utf8.encode('\uFEFF${_about()}'));
      if (_stopped) return null;
      _zip.finish();
      final made = await _file!.finish();
      _file = null;
      return made;
    } on DioException {
      rethrow; // what there is stays, to go on with
    } on Object {
      await _putDown();
      rethrow;
    }
  }

  /// It isn't wanted any more.
  Future<void> stop() {
    _stopped = true;
    return _putDown();
  }

  /// What was written can't be relied on: the next time begins at the beginning.
  Future<void> _putDown() async {
    final file = _file;
    _file = null;
    _sheets.clear();
    _have.clear();
    missing.clear();
    _after = null;
    _all = false;
    _rows = _photos = 0;
    await _written;
    await file?.discard().onError((error, _) => debugPrint('Not discarded: $error'));
  }

  Future<void> _written = Future.value();

  /// One after the other, whoever comes first.
  Future<void> _put(String path, Uint8List bytes) {
    final put = _written.then((_) async {
      final file = _file;
      if (file == null) return;
      _zip.add(path, bytes);
      await file.settle();
    });
    _written = put.onError((_, _) {});
    return put;
  }

  // ---------------------------------------------------------------- from the server ----

  static const _atOnce = 4;

  Future<void> _next() async {
    final part = await ask(_after);
    if (_stopped) return;
    _rowsInAll = part.total ?? _rowsInAll;
    final photos = part.table == 'photos';
    if (photos && _photos == 0) _photos = _rowsInAll - _rows;
    var rows = _rows;
    void tell() => onGathered((
      what: photos ? Gathering.photos : Gathering.lists,
      at: photos ? rows - (_rowsInAll - _photos) : rows,
      of: photos ? _photos : _rowsInAll,
      part: _part(rows, 0),
    ));

    tell();
    await _several(part.files, (file) async {
      if (!_have.contains(file.path)) {
        final bytes = await _get(file);
        if (_stopped) return;
        bytes == null ? missing.add(file.path) : await _put(file.path, bytes);
        _have.add(file.path);
      }
      if (!photos) return;
      rows++;
      tell();
    });
    if (_stopped) return;
    part.rows.forEach((_sheets[part.table] ??= Sheet(part.table, part.columns)).add);
    _rows += part.rows.length;
    _after = part.next;
    _all = part.next == null;
  }

  /// Those the storage didn't give, though it was there.
  final Set<String> _refused = {};

  /// Null when it can't be had, as when it was thrown away while this was going on.
  Future<Uint8List?> _get(ExportFile file) async {
    for (var tries = 0; ; tries++) {
      try {
        return await photo(file.url);
      } on DioException catch (error) {
        final said = error.response?.statusCode;
        if (said == 404 || _stopped) return null;
        if (tries < patience.length) {
          await Future<void>.delayed(patience[tries]);
          continue;
        }
        // An address can be too old: the next time there's a new one. After that it's broken,
        // and doesn't hold up the others.
        if (said != null && !_refused.add(file.path)) return null;
        rethrow;
      }
    }
  }

  /// A few at once. The first that fails is the end of it, when the others are done.
  Future<void> _several<T>(List<T> all, Future<void> Function(T one) each) async {
    final left = all.iterator;
    (Object, StackTrace)? failed;
    Future<void> some() async {
      while (failed == null && !_stopped && left.moveNext()) {
        try {
          await each(left.current);
        } on Object catch (error, trace) {
          failed ??= (error, trace);
        }
      }
    }

    await Future.wait([for (var i = 0; i < _atOnce; i++) some()]);
    if (failed case (final error, final trace)) Error.throwWithStackTrace(error, trace);
  }

  // --------------------------------------------------------------- from this phone ----

  /// Each book in a folder: its cover, and every page that has something on it.
  Future<void> _journals(Shelf shelf) async {
    // Drawing a page is faster than packing it.
    const atOnce = 3;
    final packing = Queue<Future<void>>();
    final sheet = _sheets['journals'] = Sheet('journals', [
      'book',
      'page',
      'name',
      'date',
      'tab',
      'text',
      'file',
    ]);
    final folders = <String>{};
    _pages = 0;
    try {
      for (final book in [...shelf.books]) {
        final folder = _folderFor(book.name, folders);
        for (final (number, page) in [book.front, ...book.pages].indexed) {
          if (_stopped) return;
          onGathered((
            what: Gathering.pages,
            at: _pages,
            of: _pagesInAll,
            part: _part(_rowsInAll, _pages),
          ));
          _pages++;
          if (shelf.coming.contains(page)) await shelf.onComing?.call(page);
          final came = !shelf.coming.contains(page);
          final cover = number == 0;
          final leaf = await shelf.read(page);
          if (!cover && came && leaf.isEmpty) continue;
          final path = '$folder/${'$number'.padLeft(3, '0')}.jpg';
          final words = [
            for (final thing in leaf.things)
              if (thing is Words && thing.text.trim().isNotEmpty) thing.text.trim(),
          ];
          sheet.add([
            book.name,
            cover ? '' : '$number',
            shelf.nameOf(page),
            switch (cover ? null : shelf.dayOf(page)) {
              final day? => PageLabel.dayKey(day),
              null => '',
            },
            switch (shelf.tabOf(page)) {
              final tab? => tab.word.isEmpty ? tab.colour.name : tab.word,
              null => '',
            },
            words.join('\n'),
            path,
          ]);
          if (!_have.add(path)) continue;
          final (picture, :whole) = await shelf.thumbs.draw(
            page,
            book.size,
            JournalPrint.dotsAcross(book.size),
            print: true,
            under: cover ? book : null,
          );
          if (!whole || !came) missing.add(path);
          packing.add(_packed(picture, path)..ignore());
          if (packing.length >= atOnce) await packing.removeFirst();
        }
      }
      while (packing.isNotEmpty) {
        await packing.removeFirst();
      }
    } finally {
      // None is still at it when this is over.
      await Future.wait([for (final one in packing) one.onError((_, _) {})]);
    }
  }

  /// What was planned, and how the days went. What comes back is told once, with its days.
  void _planned(Shelf shelf) {
    final plans = shelf.plans;
    final books = {for (final book in shelf.books) book.id: book.name};
    final sheet = _sheets['planner'] = Sheet('planner', [
      'book',
      'date',
      'planned',
      'text',
      'begins',
      'ends',
      'reminder',
      'repeats',
      'done',
    ]);
    String at(int? minutes) => minutes == null ? '' : clockTime(minutes);
    String kindOf(PlanKind kind) => switch (kind) {
      PlanKind.plan => tr('Schedule'),
      PlanKind.task => tr('Tasks'),
      PlanKind.note => tr('Notes'),
    };
    final rows = <(String, List<String>)>[
      for (final one in plans.entries.values)
        if (!one.skipped && books.containsKey(one.planner))
          (
            PageLabel.dayKey(one.day),
            [
              books[one.planner]!,
              PageLabel.dayKey(one.day),
              kindOf(one.kind),
              one.text,
              at(one.begins),
              at(one.ends),
              '${one.remind ?? ''}',
              '',
              if (one.done) tr('Yes') else '',
            ],
          ),
      for (final one in plans.routines.values)
        if (books.containsKey(one.planner))
          (
            PageLabel.dayKey(one.since),
            [
              books[one.planner]!,
              PageLabel.dayKey(one.since),
              kindOf(one.kind),
              one.text,
              at(one.begins),
              at(one.ends),
              '${one.remind ?? ''}',
              one.weekdays.isEmpty
                  ? tr('Every day')
                  : [
                      for (final day in [...one.weekdays]..sort()) weekdayNames[day - 1],
                    ].join(', '),
              '',
            ],
          ),
      for (final (habit, day) in plans.keptUp)
        if (books[habit.planner] case final book?)
          (
            PageLabel.dayKey(day),
            [book, PageLabel.dayKey(day), tr('Habits'), habit.name, '', '', '', '', tr('Yes')],
          ),
      for (final (planner, day, mood) in plans.moods)
        if (books[planner] case final book?)
          (
            PageLabel.dayKey(day),
            [book, PageLabel.dayKey(day), tr('Mood'), moodName(mood), '', '', '', '', ''],
          ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    rows.map((one) => one.$2).forEach(sheet.add);
  }

  Future<void> _packed(ui.Image picture, String path) async =>
      _put(path, (await packPage(picture)).jpeg);

  /// Their own stickers, stamps and paper.
  Future<void> _made(Shelf shelf) async {
    final all = {
      'stickers': [for (final one in shelf.stickers) one.id],
      'stamps': [...shelf.stamps],
      'papers': [for (final one in shelf.papers) one.picture],
    };
    for (final MapEntry(key: kind, value: pictures) in all.entries) {
      for (final (at, picture) in pictures.indexed) {
        if (_stopped) return;
        final path = 'made/$kind/${'${at + 1}'.padLeft(3, '0')}.png';
        if (!_have.add(path)) continue;
        if (!shelf.has(picture)) await shelf.onMissing?.call(picture);
        if (!shelf.has(picture)) {
          missing.add(path);
          continue;
        }
        await _put(path, await shelf.stickerFile(picture).readAsBytes());
      }
    }
  }

  static final _notInNames = RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f\s]+');
  static final _atTheEnds = RegExp(r'^[ .]+|[ .]+$');

  /// Named after the book. Two may be called the same.
  static String _folderFor(String book, Set<String> taken) {
    final words = String.fromCharCodes(book.replaceAll(_notInNames, ' ').trim().runes.take(60));
    final name = 'journals/${words.replaceAll(_atTheEnds, '')}';
    var folder = name;
    for (var i = 2; folder.endsWith('/') || !taken.add(folder.toLowerCase()); i++) {
      folder = '$name $i'.replaceFirst('/ ', '/');
    }
    return folder;
  }

  /// What's what, for who opens it years from now.
  String _about() => [
    tr('Everything you keep in snailog, as it was on {date}.', {'date': _today}),
    tr('The .csv files open in any spreadsheet app, like Google Sheets or Excel.'),
    tr(
      'Your photos are in “photos”, the pages of your digital journals in “journals”, and your own stickers, stamps and paper in “made”.',
    ),
    if (missing.isNotEmpty) [tr('These couldn’t be fetched:'), ...missing].join('\r\n'),
  ].join('\r\n\r\n');
}
