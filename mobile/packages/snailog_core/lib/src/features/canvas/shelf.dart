import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:path_provider/path_provider.dart';

import 'canvas_words.dart';
import 'things.dart';

/// The books there are, by the size of their pages in millimetres.
enum BookSize {
  a5(148, 210, 'A5'),
  b5(176, 250, 'B5'),
  b6(125, 176, 'B6'),
  a6(105, 148, 'A6'),
  traveler(110, 210, 'Traveler'),
  square(140, 140, '□');

  const BookSize(this.width, this.height, this._label);

  final double width;
  final double height;
  final String _label;
  String get label => this == square ? say('Persegi', 'Square') : _label;
  Size get page => Size(width, height);
}

/// What's printed on a page to keep the lines straight.
enum Ruling { none, dots, lines, grid }

/// The paper of a page.
class Paper {
  const Paper({this.color = const Color(0xFFFFFDF7), this.ruling = Ruling.dots});

  factory Paper.fromJson(Map<String, Object?> json) => Paper(
    color: Color(json['color'] as int? ?? 0xFFFFFDF7),
    ruling: Ruling.values.asNameMap()[json['ruling']] ?? Ruling.dots,
  );

  final Color color;
  final Ruling ruling;

  bool get isDark => color.computeLuminance() < 0.3;

  Paper copyWith({Color? color, Ruling? ruling}) =>
      Paper(color: color ?? this.color, ruling: ruling ?? this.ruling);

  Map<String, Object?> toJson() => {'color': color.toARGB32(), 'ruling': ruling.name};
}

/// One page, with what lies on it from the lowest to the topmost.
class Leaf {
  const Leaf({this.paper = const Paper(), this.things = const []});

  factory Leaf.fromJson(Map<String, Object?> json) => Leaf(
    paper: Paper.fromJson(json['paper'] as Map<String, Object?>? ?? const {}),
    things: [
      for (final thing in json['things'] as List<Object?>? ?? const [])
        ?Thing.fromJson(thing! as Map<String, Object?>),
    ],
  );

  final Paper paper;
  final List<Thing> things;

  bool get isEmpty => things.isEmpty;

  /// How much of each roll is on it.
  Map<String, double> get tape {
    final used = <String, double>{};
    for (final thing in things) {
      if (thing is Tape) used[thing.roll] = (used[thing.roll] ?? 0) + thing.length;
    }
    return used;
  }

  Map<String, Object?> toJson() => {
    'paper': paper.toJson(),
    'things': [for (final thing in things) thing.toJson()],
  };
}

class Book {
  Book({
    required this.id,
    required this.name,
    required this.size,
    required this.color,
    required this.pages,
  });

  final String id;
  String name;
  final BookSize size;
  final Color color;

  /// The ids of its pages, in order. Never none.
  final List<String> pages;
}

/// A sticker cut out of a photo.
class CutSticker {
  const CutSticker(this.id, this.ratio);

  final String id;

  /// Height to width.
  final double ratio;
}

/// How much there is of everything for free, and with PRO.
abstract final class CanvasLimits {
  static const freePages = 20;
  static const freeRoll = 2000.0;
  static const proRoll = 10000.0;
}

String freshId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 20).toRadixString(36)}';

/// The journals on this device: which books there are, and their pages, a file each. They
/// stay here for now; nothing goes to the server.
class Shelf {
  Shelf._(this._folder);

  final Directory _folder;

  final List<Book> books = [];
  final List<CutSticker> stickers = [];

  /// The page last open.
  late String book;
  late String page;

  /// What went on pages that were torn out: used up all the same.
  final Map<String, double> _gone = {};

  /// Rolls taken after the first one was finished.
  final Map<String, int> _more = {};

  /// What's on each page of every roll, so not every page has to be read to know.
  final Map<String, Map<String, double>> _onPages = {};

  static Future<Shelf> open([Directory? folder]) async {
    final place =
        folder ?? Directory('${(await getApplicationDocumentsDirectory()).path}/journal_canvas');
    await place.create(recursive: true);
    final shelf = Shelf._(place);
    await shelf._read();
    return shelf;
  }

  File get _index => File('${_folder.path}/shelf.json');
  File _leafFile(String page) => File('${_folder.path}/page_$page.json');
  File stickerFile(String id) => File('${_folder.path}/sticker_$id.png');

  Future<void> _read() async {
    try {
      final json = jsonDecode(await _index.readAsString()) as Map<String, Object?>;
      for (final one in json['books']! as List<Object?>) {
        final book = one! as Map<String, Object?>;
        books.add(
          Book(
            id: book['id']! as String,
            name: book['name']! as String,
            size: BookSize.values.asNameMap()[book['size']] ?? BookSize.a5,
            color: Color(book['color']! as int),
            pages: [...(book['pages']! as List<Object?>).cast<String>()],
          ),
        );
      }
      for (final one in json['stickers'] as List<Object?>? ?? const []) {
        final sticker = one! as Map<String, Object?>;
        stickers.add(CutSticker(sticker['id']! as String, (sticker['ratio']! as num).toDouble()));
      }
      Map<String, double> lengths(Object? json) => {
        for (final MapEntry(:key, :value) in (json as Map<String, Object?>? ?? const {}).entries)
          key: (value! as num).toDouble(),
      };
      _gone.addAll(lengths(json['gone']));
      for (final MapEntry(:key, :value) in lengths(json['more']).entries) {
        _more[key] = value.round();
      }
      for (final MapEntry(:key, :value)
          in (json['tape'] as Map<String, Object?>? ?? const {}).entries) {
        _onPages[key] = lengths(value);
      }
      books.removeWhere((book) => book.pages.isEmpty);
      final open = books.firstWhere((book) => book.id == json['book'], orElse: () => books.first);
      book = open.id;
      page = open.pages.contains(json['page']) ? json['page']! as String : open.pages.first;
    } on Object {
      // Nothing there yet, or not to be read: a first book. The files of pages stay.
      if (await _index.exists()) {
        await _index.copy('${_index.path}.${DateTime.now().millisecondsSinceEpoch}');
      }
      books
        ..clear()
        ..add(
          Book(
            id: freshId(),
            name: say('Jurnal harian', 'Daily journal'),
            size: BookSize.a5,
            color: const Color(0xFFC9654F),
            pages: [freshId()],
          ),
        );
      book = books.first.id;
      page = books.first.pages.first;
    }
  }

  Book get current => books.firstWhere((one) => one.id == book);
  int get pageCount => books.fold(0, (count, book) => count + book.pages.length);

  // One after another, so an older state never lands on top of a newer one.
  Future<void> _writing = Future.value();
  Future<void> _write(File file, Object? json) {
    final text = jsonEncode(json);
    final written = _writing.then((_) async {
      final fresh = File('${file.path}.new');
      await fresh.writeAsString(text, flush: true);
      await fresh.rename(file.path);
    });
    // One that fails (a full phone) doesn't hold up the next.
    _writing = written.then((_) {}, onError: (Object _) {});
    return written;
  }

  Future<void> save() => _write(_index, {
    'books': [
      for (final book in books)
        {
          'id': book.id,
          'name': book.name,
          'size': book.size.name,
          'color': book.color.toARGB32(),
          'pages': book.pages,
        },
    ],
    'stickers': [
      for (final sticker in stickers) {'id': sticker.id, 'ratio': sticker.ratio},
    ],
    'book': book,
    'page': page,
    'gone': _gone,
    'more': _more,
    'tape': _onPages,
  });

  Future<Leaf> read(String page) async {
    await _writing;
    final file = _leafFile(page);
    if (!await file.exists()) return const Leaf();
    try {
      return Leaf.fromJson(jsonDecode(await file.readAsString()) as Map<String, Object?>);
    } on Object {
      // Not to be read: put aside, so an empty page doesn't land on top of it.
      await file.copy('${file.path}.${DateTime.now().millisecondsSinceEpoch}');
      return const Leaf();
    }
  }

  Future<void> write(String page, Leaf leaf) {
    _onPages[page] = leaf.tape;
    return _write(_leafFile(page), leaf.toJson());
  }

  /// New pages with [leaves] on them, after the one that's open. The ids they got.
  Future<List<String>> insert(List<Leaf> leaves) async {
    final ids = [for (final _ in leaves) freshId()];
    final pages = current.pages;
    pages.insertAll(pages.indexOf(page) + 1, ids);
    for (final (index, id) in ids.indexed) {
      await write(id, leaves[index]);
    }
    await save();
    return ids;
  }

  Future<void> addBook(Book added) async {
    books.add(added);
    book = added.id;
    page = added.pages.first;
    await save();
  }

  /// Tears a page out; its washi is gone with it. A book without pages is gone too, but for
  /// the last one, which gets a new page.
  Future<void> tear(String torn) async {
    for (final MapEntry(:key, :value) in (_onPages.remove(torn) ?? const {}).entries) {
      _gone[key] = (_gone[key] ?? 0) + value;
    }
    final from = books.firstWhere((book) => book.pages.contains(torn));
    final index = from.pages.indexOf(torn);
    from.pages.removeAt(index);
    if (from.pages.isEmpty) {
      books.length > 1 ? books.remove(from) : from.pages.add(freshId());
    }
    if (torn == page) {
      final next = books.contains(from) ? from : books.first;
      book = next.id;
      page = next.pages[math.min(index, next.pages.length - 1)];
    }
    await save();
    final file = _leafFile(torn);
    if (await file.exists()) await file.delete();
  }

  /// How much is left on [roll]. [open] is what's on the open page now.
  double left(String roll, {required Map<String, double> open, required bool pro}) {
    var used = (_gone[roll] ?? 0) + (open[roll] ?? 0);
    for (final MapEntry(:key, :value) in _onPages.entries) {
      if (key != page) used += value[roll] ?? 0;
    }
    return math.max(0, rollLength(pro: pro) * (1 + (_more[roll] ?? 0)) - used);
  }

  static double rollLength({required bool pro}) =>
      pro ? CanvasLimits.proRoll : CanvasLimits.freeRoll;

  Future<void> anotherRoll(String roll) {
    _more[roll] = (_more[roll] ?? 0) + 1;
    return save();
  }

  Future<CutSticker> addSticker(List<int> png, double ratio) async {
    final sticker = CutSticker(freshId(), ratio);
    await stickerFile(sticker.id).writeAsBytes(png, flush: true);
    stickers.add(sticker);
    await save();
    return sticker;
  }

  /// Out of the sticker book. Its picture stays, for the pages it's on.
  Future<void> dropSticker(CutSticker sticker) {
    stickers.remove(sticker);
    return save();
  }
}
