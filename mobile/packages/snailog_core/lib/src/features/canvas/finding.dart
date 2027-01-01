import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;

import '../../i18n/dates.dart';
import 'plan_page.dart' show isPlanned, isWritten;
import 'shelf.dart';
import 'showing.dart';
import '../../core/json.dart';

/// What there is on a page to find it by: the words on it, and what was used that can have a
/// hashtag.
typedef _Said = ({int stamp, bool bare, String words, List<String> things});

/// A page that was looked for.
class FoundPage {
  const FoundPage({
    required this.page,
    required this.book,
    required this.number,
    this.day,
    this.said = '',
    this.at = const [],
  });

  final String page;
  final Book book;
  final int number;
  final DateTime? day;

  /// A line of what's written on it, or said about it, and the parts of that line that were
  /// asked for.
  final String said;
  final List<(int, int)> at;
}

/// The pages of one month, the last one first.
class FoundMonth {
  FoundMonth(this.year, this.month);

  final int year;
  final int month;
  final List<FoundPage> pages = [];
}

/// Finds pages among all there are. What's on them is read once, away from the screen, and
/// remembered in a file: with hundreds of pages that would take too long each time.
class Finding extends ChangeNotifier {
  Finding(this.shelf);

  final Shelf shelf;
  final Map<String, _Said> _known = {};
  static const _atOnce = 40;

  bool _ready = false;
  Future<void>? _looking;
  bool _again = false;
  bool _gone = false;

  /// Whether everything that's on this phone was looked at.
  bool get isReady => _ready;

  /// Reads what's new; it can be asked while it still does. Rings after every part.
  Future<void> look() {
    _again = true;
    return _looking ??= _look().whenComplete(() => _looking = null);
  }

  Future<void> _look() async {
    if (_known.isEmpty) await _remembered();
    while (_again && !_gone) {
      _again = false;
      await shelf.written;
      await shelf.lookAtPages();
      final here = {for (final book in shelf.books) ...book.pages};
      final before = _known.length;
      _known.removeWhere((page, _) => !here.contains(page));
      final news = [
        for (final page in here)
          if (shelf.changedAt(page) case final stamp? when _known[page]?.stamp != stamp)
            (page, stamp, shelf.pageFile(page).path),
      ];
      for (var from = 0; from < news.length && !_gone; from += _atOnce) {
        final some = [...news.skip(from).take(_atOnce)];
        final read = await _read(some);
        for (final (index, (page, _, _)) in some.indexed) {
          _known[page] = read[index];
        }
        if (!_gone) notifyListeners();
      }
      if (news.isNotEmpty || before != _known.length) await _remember();
    }
    _ready = true;
    if (!_gone) notifyListeners();
  }

  static Future<List<_Said>> _read(List<(String, int, String)> some) =>
      Isolate.run(() => [for (final (_, stamp, path) in some) _wordsIn(File(path), stamp)]);

  /// What's on the page in [file], without making things of it.
  static _Said _wordsIn(File file, int stamp) {
    final words = <String>[];
    final things = <String>{};
    var bare = true;
    try {
      final json = jsonOf(file.readAsBytesSync()) as Map<String, Object?>;
      if (json['paper'] case {'photo': final String paper}) things.add('paper:$paper');
      for (final thing in json['things'] as List<Object?>? ?? const []) {
        bare = false;
        // Of a planner only what somebody wrote: its headings are on every page.
        if (thing case {'id': final String id} when isPlanned(id) && !isWritten(id)) continue;
        switch (thing) {
          case {'kind': 'words', 'text': final String text} when text.trim().isNotEmpty:
            words.add(text.trim());
          case {'kind': 'sticker', 'picture': final String picture}:
            things.add(picture);
          case {'kind': 'tape', 'roll': final String roll}:
            things.add('washi:$roll');
          case {'kind': 'ink', 'strokes': final List<Object?> strokes}:
            for (final stroke in strokes) {
              if (stroke case {'print': final String print}) things.add('stamp:$print');
            }
        }
      }
    } on Object {
      // Not to be read, or gone in the meantime: found by its day and its name.
    }
    return (stamp: stamp, bare: bare, words: words.join('\n'), things: [...things]);
  }

  File get _file => shelf.wordsFile;

  Future<void> _remembered() async {
    try {
      final json = jsonOf(await _file.readAsBytes()) as Map<String, Object?>;
      if (json['v'] != 1) return;
      for (final MapEntry(:key, :value) in (json['pages']! as Map<String, Object?>).entries) {
        final [stamp, bare, words, things] = value! as List<Object?>;
        _known[key] = (
          stamp: stamp! as int,
          bare: bare! as bool,
          words: words! as String,
          things: [...(things! as List<Object?>).cast<String>()],
        );
      }
    } on Object {
      // Not there yet: all of them are read.
    }
  }

  Future<void> _remember() async {
    try {
      final text = jsonEncode({
        'v': 1,
        'pages': {
          for (final MapEntry(:key, :value) in _known.entries)
            key: [value.stamp, value.bare, value.words, value.things],
        },
      });
      final fresh = File('${_file.path}.new');
      await fresh.writeAsString(text, flush: true);
      await fresh.rename(_file.path);
    } on Object catch (error) {
      debugPrint('journal: words not remembered: $error'); // read again the next time
    }
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  // ------------------------------------------------------------------------- finding ----

  /// Pages with all of [wanted] on or about them, the last day first; all of them when nothing
  /// is asked. Of one [book], or one [month]; only [marked] ones, or those with one [tab].
  List<FoundPage> find(
    String wanted, {
    Book? book,
    (int, int)? month,
    bool marked = false,
    PageTab? tab,
  }) {
    final asked = _parts(wanted);
    final found = <FoundPage>[];
    for (final one in book == null ? shelf.books : [book]) {
      for (final (index, page) in one.pages.indexed) {
        // The empty one a new page is begun on.
        if (index == one.pages.length - 1 && _isBlank(page)) continue;
        if (marked) {
          final its = shelf.tabOf(page);
          if (tab == null ? its == null : its != tab) continue;
        }
        final day = shelf.dayOf(page);
        if (month != null && (day == null || (day.year, day.month) != month)) continue;
        final said = _matches(asked, page, index + 1, day);
        if (said == null) continue;
        found.add(
          FoundPage(page: page, book: one, number: index + 1, day: day, said: said.$1, at: said.$2),
        );
      }
    }
    final place = {for (final (index, one) in found.indexed) one: index};
    // Of one day the page further on in the book is the newer one.
    return found..sort((a, b) {
      final later = switch ((a.day, b.day)) {
        (final one?, final two?) => two.compareTo(one),
        (null, null) => 0,
        (null, _) => 1,
        _ => -1,
      };
      return later != 0 ? later : place[b]!.compareTo(place[a]!);
    });
  }

  bool _isBlank(String page) =>
      !shelf.coming.contains(page) &&
      shelf.nameOf(page).isEmpty &&
      shelf.tabOf(page) == null &&
      (_known[page]?.bare ?? shelf.changedAt(page) == null);

  /// The months there are pages of, the last one first. Those without a day aren't in any.
  List<FoundMonth> months({Book? book}) {
    final all = <FoundMonth>[];
    for (final one in find('', book: book)) {
      final day = one.day;
      if (day == null) continue;
      if (all.isEmpty || all.last.year != day.year || all.last.month != day.month) {
        all.add(FoundMonth(day.year, day.month));
      }
      all.last.pages.add(one);
    }
    return all;
  }

  static List<String> _parts(String wanted) => [
    for (final part in plain(wanted).split(RegExp(r'[\s,]+')))
      if (part.isNotEmpty && part != '#') part,
  ];

  /// What to show of [page] when all of [asked] is there; null when something isn't.
  (String, List<(int, int)>)? _matches(List<String> asked, String page, int number, DateTime? day) {
    if (asked.isEmpty) return ('', const []);
    final (name, post, known) = (shelf.nameOf(page), shelf.postWith(page), _known[page]);
    final planned = planIn(page);
    final days = planned == null
        ? const <DateTime>[]
        : shelf.plans.eachOf(planned.$1).daysOf(planned.$2);
    final lines = [
      if (known != null) ...known.words.split('\n'),
      if (post != null) ...post.words.split('\n'),
      // Of a long one the page only has how it begins, and of a full day some of it.
      if (planned case (final planner, final begins)?)
        if (days.length < 2)
          ...?shelf.plans.on(planner, begins).note?.text.split('\n')
        else
          for (final day in days)
            for (final one in shelf.plans.entriesOn(planner, day)) ...one.text.split('\n'),
    ];
    final (plainName, plainLines) = (plain(name), [...lines.map(plain)]);
    final plainTab = plain(shelf.tabOf(page)?.word ?? '');
    final tags = {
      ...?post?.tags.map(plain),
      if (known != null)
        for (final id in known.things) ...?shelf.tags[id]?.map(plain),
    };
    late final date = [
      if (day != null) _dayWords(day),
      // Any day of a week or a month; a year has all of them.
      if (days.length > 1) _dayWords(days.last),
      if (days.length > 1 && days.length < 32)
        for (final day in days) '${day.day}',
    ].join(' ');
    for (final part in asked) {
      final there = part.startsWith('#')
          ? tags.any((tag) => tag.startsWith(part.substring(1)))
          : _isIn(part, plainName) ||
                _isIn(part, plainTab) ||
                plainLines.any((line) => _isIn(part, line)) ||
                tags.any((tag) => tag.contains(part)) ||
                // By itself: page 12.
                (asked.length == 1 && part == '$number') ||
                _isDate(part, date);
      if (!there) return null;
    }
    // The line that says most of it.
    var best = -1;
    var most = 0;
    for (final (index, line) in plainLines.indexed) {
      final many = asked.where((part) => _isIn(part, line)).length;
      if (many > most) (best, most) = (index, many);
    }
    if (best >= 0) return _aroundIt(lines[best], plainLines[best], asked);
    final tag = tags.where((tag) => asked.any((part) => tag.contains(part.replaceAll('#', ''))));
    return tag.isEmpty ? ('', const []) : ('#${tag.first}', const []);
  }

  static bool _isIn(String part, String text) => text.contains(part);

  /// A number is a whole day or year of it, not part of one: 2 isn't in 2026.
  static bool _isDate(String part, String date) {
    if (date.isEmpty) return false;
    if (!RegExp(r'^\d+$').hasMatch(part)) return date.contains(part);
    final numbers = date.split(RegExp(r'[^\d]+'));
    return numbers.contains(part);
  }

  /// "28 december dec 2026", in the words of the app.
  static String _dayWords(DateTime day) => plain(
    '${day.day} ${monthNames[day.month - 1]} ${shortMonth(day.month)} ${day.year} '
    '${monthOfYear(day.year, day.month)} ${PageLabel.dayKey(day)} '
    '${day.year}年${day.month}月${day.day}日',
  );

  static const _long = 90;

  /// Not all of a long line, but where it is.
  static (String, List<(int, int)>) _aroundIt(String line, String plainLine, List<String> asked) {
    // Another length than before: where it is can't be told.
    if (line.length != plainLine.length) return (line, const []);
    final first = asked.map(plainLine.indexOf).where((at) => at >= 0).fold(line.length, _least);
    var from = first <= 30 || line.length <= _long ? 0 : first - 24;
    // From the beginning of a word.
    if (from > 0) {
      final space = line.indexOf(' ', from);
      if (space >= 0 && space < first) from = space + 1;
    }
    final text = '${from == 0 ? '' : '…'}${line.substring(from)}';
    final shift = from == 0 ? 0 : from - 1;
    final spots = <(int, int)>[];
    for (final part in asked) {
      for (
        var at = plainLine.indexOf(part, from);
        at >= 0;
        at = plainLine.indexOf(part, at + part.length)
      ) {
        spots.add((at - shift, at - shift + part.length));
      }
    }
    spots.sort((a, b) => a.$1.compareTo(b.$1));
    final apart = <(int, int)>[];
    for (final spot in spots) {
      if (apart.isEmpty || spot.$1 >= apart.last.$2) apart.add(spot);
    }
    return (text, apart);
  }

  static int _least(int a, int b) => a < b ? a : b;
}

const _letters = {
  'a': 'àáâãäåāăą',
  'c': 'çćč',
  'd': 'ďđ',
  'e': 'èéêëēęě',
  'g': 'ğ',
  'i': 'ìíîïīı',
  'l': 'łľ',
  'n': 'ñńň',
  'o': 'òóôõöøōő',
  'r': 'řŕ',
  's': 'śšşș',
  't': 'ťțţ',
  'u': 'ùúûüūůű',
  'y': 'ýÿ',
  'z': 'źżž',
  "'": '’‘',
};
final _plain = {
  for (final MapEntry(:key, :value) in _letters.entries)
    for (final letter in value.split('')) letter: key,
};
final _dressed = RegExp('[${_letters.values.join()}]');

/// [text] without capitals and accents, for whoever types "cafe" and wrote "Café".
String plain(String text) =>
    text.toLowerCase().replaceAllMapped(_dressed, (one) => _plain[one[0]!]!);
