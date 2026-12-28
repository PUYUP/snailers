import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueNotifier, VoidCallback;
import 'package:path_provider/path_provider.dart';

import '../../i18n/tr.dart';
import 'colour_sheet.dart';
import 'recording.dart';
import 'rolls.dart' show OwnWashi, endlessRolls, ownWashi;
import 'things.dart';
import 'used.dart' show PageUse;
import 'thumbs.dart';

part 'shelf_kept.dart';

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
  String get label => this == square ? tr('Square') : _label;
  Size get page => Size(width, height);
}

/// What's printed on a page to keep the lines straight.
enum Ruling { none, dots, lines, grid }

/// Paper made from a photo; its picture is kept as [id].
class PhotoPaper {
  const PhotoPaper({required this.id, required this.average, required this.strength});

  factory PhotoPaper.fromJson(Map<String, Object?> json) => PhotoPaper(
    id: json['id']! as String,
    average: Color(json['average']! as int),
    strength: (json['strength']! as num).toDouble(),
  );

  final String id;

  /// The colour of the photo from afar.
  final Color average;

  /// How much of the photo is to be seen, 0 to 1.
  final double strength;

  static const under = Color(0xFFFFFDF7);

  Color get color => Color.lerp(under, average, strength)!;

  Map<String, Object?> toJson() => {'id': id, 'average': average.toARGB32(), 'strength': strength};
}

/// Those of the shelf that's open.
final Map<String, PhotoPaper> photoPapers = {};

/// Those of pages of others, while they're looked at.
final Map<String, PhotoPaper> othersPapers = {};

PhotoPaper? photoPaperOf(String? id) => photoPapers[id] ?? othersPapers[id];

/// The paper of a page.
class Paper {
  const Paper({this.color = const Color(0xFFFFFDF7), this.ruling = Ruling.dots, this.photo});

  factory Paper.fromJson(Map<String, Object?> json) => Paper(
    color: Color(json['color'] as int? ?? 0xFFFFFDF7),
    ruling: Ruling.values.asNameMap()[json['ruling']] ?? Ruling.dots,
    photo: json['photo'] as String?,
  );

  final Color color;
  final Ruling ruling;

  /// The id of a [PhotoPaper], in place of the [color].
  final String? photo;

  /// As it looks from afar.
  Color get look => photoPaperOf(photo)?.color ?? color;

  bool get isDark => look.computeLuminance() < 0.3;

  Paper withColor(Color color) => Paper(color: color, ruling: ruling);
  Paper withPhoto(String photo) => Paper(color: color, ruling: ruling, photo: photo);
  Paper withRuling(Ruling ruling) => Paper(color: color, ruling: ruling, photo: photo);

  Map<String, Object?> toJson() => {
    'color': color.toARGB32(),
    'ruling': ruling.name,
    'photo': ?photo,
  };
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

/// What's printed on the cover of a book.
enum CoverPrint { none, dots, stripes, checks }

/// How a book looks from the front.
class Cover {
  const Cover({
    required this.color,
    this.print = CoverPrint.none,
    this.sticker,
    this.scattered = false,
    this.named,
    this.photo,
    this.source,
    this.part = const Rect.fromLTWH(0, 0, 1, 1),
    this.tilt = 0,
  });

  factory Cover.fromJson(Map<String, Object?> json, Color color) => Cover(
    color: color,
    print: CoverPrint.values.asNameMap()[json['print']] ?? CoverPrint.none,
    sticker: json['sticker'] as String?,
    scattered: json['scattered'] as bool? ?? false,
    named: json['named'] as bool?,
    photo: json['photo'] as String?,
    source: json['source'] as String?,
    part: switch (json['part']) {
      [final num left, final num top, final num right, final num bottom] => Rect.fromLTRB(
        left.toDouble(),
        top.toDouble(),
        right.toDouble(),
        bottom.toDouble(),
      ),
      _ => const Rect.fromLTWH(0, 0, 1, 1),
    },
    tilt: (json['tilt'] as num? ?? 0).toDouble(),
  );

  final Color color;
  final CoverPrint print;

  /// The id of a sticker on it: one large, or [scattered] all over.
  final String? sticker;
  final bool scattered;

  /// With the name of the book on a label. Null: only while nothing is stuck on it, as then
  /// people write their own.
  final bool? named;

  /// The picture on it as it's seen, and the whole photo with the [part] of it that was
  /// chosen (0 to 1) and how far that's turned on it, to choose again.
  final String? photo;
  final String? source;
  final Rect part;
  final double tilt;

  Cover _with({
    Color? color,
    CoverPrint? print,
    bool? named,
    (String?, bool)? sticker,
    (String?, String?, Rect, double)? photo,
  }) => Cover(
    color: color ?? this.color,
    print: print ?? this.print,
    named: named ?? this.named,
    sticker: sticker == null ? this.sticker : sticker.$1,
    scattered: sticker?.$2 ?? scattered,
    photo: photo == null ? this.photo : photo.$1,
    source: photo == null ? source : photo.$2,
    part: photo?.$3 ?? part,
    tilt: photo?.$4 ?? tilt,
  );

  Cover withColor(Color color) => _with(color: color);
  Cover withPrint(CoverPrint print) => _with(print: print);
  Cover withName(bool named) => _with(named: named);
  Cover withSticker(String? sticker, {required bool scattered}) =>
      _with(sticker: (sticker, scattered));
  Cover withPhoto(String photo, {required String source, required Rect part, double tilt = 0}) =>
      _with(photo: (photo, source, part, tilt));
  Cover withoutPhoto() => _with(photo: (null, null, const Rect.fromLTWH(0, 0, 1, 1), 0));

  Map<String, Object?> toJson() => {
    if (print != CoverPrint.none) 'print': print.name,
    'sticker': ?sticker,
    if (scattered) 'scattered': true,
    'named': ?named,
    if (photo != null) ...{
      'photo': photo,
      'source': source,
      'part': [part.left, part.top, part.right, part.bottom],
      if (tilt != 0) 'tilt': tilt,
    },
  };
}

class Book {
  Book({
    required this.id,
    required this.name,
    required this.size,
    required this.cover,
    required this.pages,
    this.decorated = false,
    this.fresh = false,
  });

  final String id;
  String name;
  final BookSize size;
  Cover cover;

  /// Whether something is stuck on its cover.
  bool decorated;
  bool get showsName => cover.named ?? !decorated;

  /// The one that's there to begin with, and nobody has touched yet.
  bool fresh;

  /// The page with what was stuck on its cover: not one of its pages.
  String get front => '$frontMark$id';
  static const frontMark = 'front_';

  /// The ids of its pages, in order. Never none.
  final List<String> pages;
}

/// A sticker cut out of a photo.
class CutSticker {
  const CutSticker(this.id, this.ratio);

  final String id;

  /// Height to width.
  final double ratio;

  /// Postage stamps are stickers in all but where they lie in the collection.
  bool get isPostage => id.startsWith('post_');
}

/// A page laid out by the user, to be used again.
class Layout {
  const Layout({required this.id, required this.name, required this.size, required this.things});

  final String id;
  final String name;

  /// Of the page it was made on.
  final Size size;
  final List<Thing> things;

  /// What's on it, on a page of [page]: as large as fits there.
  List<Thing> on(Size page) {
    final scale = math.min(page.width / size.width, page.height / size.height);
    final groups = <String, String>{};
    return [
      for (final thing in things)
        thing
            .moved(size.center(Offset.zero), page.center(Offset.zero), scale: scale)
            .marked(
              id: freshId(),
              locked: true,
              printed: true,
              group: () => thing.group == null ? null : groups[thing.group!] ??= freshId(),
            ),
    ];
  }
}

/// How much there is of everything for free, and with PRO.
abstract final class CanvasLimits {
  static const freeRoll = 2000.0;

  /// Paper that can be made from photos.
  static const freePapers = 2;

  /// Washi of one's own that can be made.
  static const freeWashi = 2;

  /// Stamps that can be made from photos.
  static const freeStamps = 2;

  /// Postage stamps that can be made from photos.
  static const freePostage = 20;

  /// From here on it's told that a roll is nearly finished.
  static const nearlyOut = 300.0;
}

String freshId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 20).toRadixString(36)}';

/// What was made by someone else ends with this: it doesn't count for what's free, and it
/// isn't one's own to show.
const _took = '_took';
bool isTaken(String id) => id.endsWith(_took);

/// What to call something here that's called [id] by who made it.
String takenId(String id) {
  final kind = ['post_', 'stamp_', 'own_'].where(id.startsWith).firstOrNull ?? '';
  return '$kind${freshId()}$_took';
}

/// Who can see a page, and what's said about it in the feed.
class Post {
  const Post({
    this.public = false,
    this.words = '',
    this.tags = const [],
    this.creation,
    this.photo,
    this.more = const [],
    this.layouts = const [],
    this.making = false,
    this.used = const [],
    this.unlisted = false,
  });

  factory Post.fromJson(Map<String, Object?> json) => Post(
    public: json['public'] as bool? ?? false,
    words: json['words'] as String? ?? '',
    tags: [...(json['tags'] as List<Object?>? ?? const []).cast<String>()],
    creation: json['creation'] as String?,
    photo: json['photo'] as String?,
    more: [
      for (final one in json['more'] as List<Object?>? ?? const [])
        if (one case {'page': final String page}) (page: page, photo: one['photo'] as String?),
    ],
    layouts: [
      for (final one in json['layouts'] as List<Object?>? ?? const []) one as Map<String, Object?>?,
    ],
    making: json['making'] as bool? ?? false,
    used: [
      for (final one in json['used'] as List<Object?>? ?? const [])
        [...(one as List<Object?>? ?? const []).cast<Map<String, Object?>>()],
    ],
    unlisted: json['unlisted'] as bool? ?? false,
  );

  /// What the names of its pictures begin with; the small one of a page ends with [small],
  /// that of what it was made with with [swatches].
  static const mark = 'shown_', small = '_s', swatches = '_u';

  /// Pages in one post, after the first.
  static const mostMore = 9;

  final bool public;
  final String words;
  final List<String> tags;

  /// What it's called on the server; null until it's shown for the first time.
  final String? creation;

  /// The page as it was last shown: the name of a picture.
  final String? photo;

  /// The pages that go with it in the same post, in their order.
  final List<({String page, String? photo})> more;

  /// Where there's something on each of the pages, for others to set out one like it.
  final List<Map<String, Object?>?> layouts;

  /// Whether others can see how it was made.
  final bool making;

  /// What each of the pages was made with (`Used.toJson`).
  final List<List<Map<String, Object?>>> used;

  /// Whether that's for nobody else.
  final bool unlisted;

  /// In the feed, or on its way there.
  bool get isShown => public && creation != null;
  bool get isNothing => !public && words.isEmpty && tags.isEmpty && creation == null;

  /// Of the pages, as far as they were made.
  List<String> get names => [
    for (final name in [photo, for (final one in more) one.photo])
      if (name != null && name.startsWith(mark)) name,
  ];

  List<String> get pictures => [
    for (final name in names) ...[name, '$name$small', if (used.isNotEmpty) '$name$swatches'],
  ];

  Post but({
    bool? public,
    String? words,
    List<String>? tags,
    String? creation,
    String? photo,
    List<({String page, String? photo})>? more,
    List<Map<String, Object?>?>? layouts,
    bool? making,
    List<List<Map<String, Object?>>>? used,
    bool? unlisted,
  }) => Post(
    public: public ?? this.public,
    words: words ?? this.words,
    tags: tags ?? this.tags,
    creation: creation ?? this.creation,
    photo: photo ?? this.photo,
    more: more ?? this.more,
    layouts: layouts ?? this.layouts,
    making: making ?? this.making,
    used: used ?? this.used,
    unlisted: unlisted ?? this.unlisted,
  );

  /// Without the page called [page], which isn't the first one.
  Post without(String page) {
    final at = more.indexWhere((one) => one.page == page);
    return at < 0
        ? this
        : but(
            more: [...more]..removeAt(at),
            layouts: [
              for (final (index, one) in layouts.indexed)
                if (index != at + 1) one,
            ],
            used: [
              for (final (index, one) in used.indexed)
                if (index != at + 1) one,
            ],
          );
  }

  /// What isn't there is left out, as on the server.
  Map<String, Object?> toJson() => {
    if (public) 'public': true,
    if (words.isNotEmpty) 'words': words,
    if (tags.isNotEmpty) 'tags': tags,
    'creation': ?creation,
    'photo': ?photo,
    if (more.isNotEmpty)
      'more': [
        for (final one in more) {'page': one.page, 'photo': ?one.photo},
      ],
    if (layouts.isNotEmpty) 'layouts': layouts,
    if (making) 'making': true,
    if (used.isNotEmpty) 'used': used,
    if (unlisted) 'unlisted': true,
  };
}

/// The journals on this device: which books there are, and their pages, a file each. All of
/// it is in the database of the server as well (see `journal_keeper.dart`); this is what makes
/// it work without internet.
class Shelf {
  Shelf._(this._folder);

  final Directory _folder;

  final List<Book> books = [];
  final List<CutSticker> stickers = [];
  final List<OwnWashi> washi = [];

  /// Stamps made from photos, the newest first: the names of their pictures.
  final List<String> stamps = [];
  final List<Layout> layouts = [];
  final List<PhotoPaper> papers = [];

  /// As they were read; from then on they're in [ownColours].
  List<Color> _colours = const [];

  /// Words that stickers and washi were given, by their id, to find them again.
  final Map<String, Set<String>> tags = {};

  /// Pages that aren't private, or weren't, by their id. More in `showing.dart`.
  final Map<String, Post> posts = {};

  /// The page last open.
  String book = '';
  String page = '';

  /// What went on pages that were torn out: used up all the same.
  final Map<String, double> _gone = {};

  /// How often each page was written since the app started.
  final Map<String, int> _times = {};

  /// What's on each page of every roll, so not every page has to be read to know.
  final Map<String, Map<String, double>> _onPages = {};

  /// What pages are made with, as it was last counted (`used.dart`).
  final Map<String, (int?, PageUse)> uses = {};

  /// There's one of it in the app, whichever pages show what's on it.
  static final Map<String, Future<Shelf>> _shelves = {};

  /// Whose journals are to be opened: each account on this phone has its own.
  static Future<String?> Function()? account;

  static Future<String> _place() async {
    final root = (await getApplicationDocumentsDirectory()).path;
    final before = Directory('$root/journal_canvas');
    final owner = await account?.call();
    if (owner == null) return before.path;
    final own = Directory('$root/journals/$owner');
    // From before there were accounts here: of whoever comes first.
    if (!own.existsSync() && before.existsSync()) {
      own.parent.createSync(recursive: true);
      before.renameSync(own.path);
    }
    return own.path;
  }

  static Future<Shelf> open([Directory? folder]) async {
    if (folder != null) return _openIn(folder);
    final path = await _place();
    // Its washi and colours are to be found from everywhere, so there's one open at a time.
    _shelves.removeWhere((other, _) => other != path);
    try {
      return await (_shelves[path] ??= _openIn(Directory(path)));
    } on Object {
      // The next one may have better luck.
      unawaited(_shelves.remove(path));
      rethrow;
    }
  }

  static Future<Shelf> _openIn(Directory place) async {
    await place.create(recursive: true);
    final shelf = Shelf._(place);
    await shelf._read();
    photoPapers
      ..clear()
      ..addAll({for (final one in shelf.papers) one.id: one});
    ownColours
      ..onChange = null
      ..value = shelf._colours
      ..onChange = shelf.save;
    ownWashi
      ..clear()
      ..addAll({for (final one in shelf.washi) one.id: one});
    return shelf;
  }

  /// Rings when something changed that didn't come from the pages that are open: it came
  /// from another device, or a picture that was still on its way.
  final ValueNotifier<int> arrived = ValueNotifier(0);

  /// Told of everything that's written, and of a page that's put down.
  VoidCallback? onWritten;

  /// Gets the picture called this from the server, for a page that needs it now.
  Future<bool> Function(String id)? onMissing;

  /// The pages that someone has in hand right now.
  final Map<String, int> _held = {};
  bool get inHand => _held.isNotEmpty;

  void hold(String page) => _held[page] = (_held[page] ?? 0) + 1;
  void release(String page) {
    final others = (_held.remove(page) ?? 1) - 1;
    if (others > 0) _held[page] = others;
    onWritten?.call();
  }

  /// Nothing was here yet, or nothing that could be read.
  bool anew = false;

  /// Its pages in small.
  late final Thumbs thumbs = Thumbs(this, _folder);

  File get _index => File('${_folder.path}/shelf.json');
  File _leafFile(String page) => File('${_folder.path}/page_$page.json');

  /// How pages were made (`recording.dart`): a file for each piece, those that are still being
  /// written, and what was on each page at the end of its last one.
  File recordingFile(String key) => File('${_folder.path}/recording_$key.gz');
  File get recordedFile => File('${_folder.path}/recorded.json');
  final Set<String> recording = {};
  final Map<String, String> recordedMarks = {};

  /// The seconds someone was at each piece.
  final Map<String, int> times = {};
  File get timesFile => File('${_folder.path}/times.json');

  /// Recordings are written one after the other: two may be for the same file.
  Future<void> keeping = Future.value();

  Future<void> _forgetRecordings(String page) async {
    recordedMarks.remove(page);
    times.removeWhere((key, _) => pageOfPiece(key) == page);
    for (final key in recordedPieces(page)) {
      await recordingFile(key).delete();
    }
  }

  File stickerFile(String id) => File('${_folder.path}/sticker_$id.png');

  Future<void> _read() async {
    try {
      if (recordedFile.existsSync()) {
        final marks = jsonDecode(await recordedFile.readAsString()) as Map<String, Object?>;
        recordedMarks.addAll(marks.cast());
      }
    } on Object {
      // Each page is written down anew then.
    }
    try {
      if (timesFile.existsSync()) {
        times.addAll((jsonDecode(await timesFile.readAsString()) as Map<String, Object?>).cast());
      }
    } on Object {
      // The server knows them too.
    }
    try {
      final json = jsonDecode(await _index.readAsString()) as Map<String, Object?>;
      for (final one in json['books']! as List<Object?>) {
        final book = one! as Map<String, Object?>;
        books.add(
          Book(
            id: book['id']! as String,
            name: book['name']! as String,
            size: BookSize.values.asNameMap()[book['size']] ?? BookSize.a5,
            cover: Cover.fromJson(
              book['cover'] as Map<String, Object?>? ?? const {},
              Color(book['color']! as int),
            ),
            pages: [...(book['pages']! as List<Object?>).cast<String>()],
            fresh: book['fresh'] == true,
          ),
        );
      }
      for (final one in json['stickers'] as List<Object?>? ?? const []) {
        final sticker = one! as Map<String, Object?>;
        stickers.add(CutSticker(sticker['id']! as String, (sticker['ratio']! as num).toDouble()));
      }
      _colours = [
        for (final one in json['colours'] as List<Object?>? ?? const []) Color(one! as int),
      ];
      stamps.addAll((json['stamps'] as List<Object?>? ?? const []).cast<String>());
      for (final one in json['washi'] as List<Object?>? ?? const []) {
        washi.add(OwnWashi.fromJson(one! as Map<String, Object?>));
      }
      for (final MapEntry(:key, :value)
          in (json['tags'] as Map<String, Object?>? ?? const {}).entries) {
        tags[key] = {...(value! as List<Object?>).cast<String>()};
      }
      for (final MapEntry(:key, :value)
          in (json['posts'] as Map<String, Object?>? ?? const {}).entries) {
        posts[key] = Post.fromJson(value! as Map<String, Object?>);
      }
      for (final one in json['papers'] as List<Object?>? ?? const []) {
        papers.add(PhotoPaper.fromJson(one! as Map<String, Object?>));
      }
      for (final one in json['layouts'] as List<Object?>? ?? const []) {
        final layout = one! as Map<String, Object?>;
        final [width, height] = (layout['size']! as List<Object?>).cast<num>();
        layouts.add(
          Layout(
            id: layout['id']! as String,
            name: layout['name']! as String,
            size: Size(width.toDouble(), height.toDouble()),
            things: Leaf.fromJson(layout).things,
          ),
        );
      }
      Map<String, double> lengths(Object? json) => {
        for (final MapEntry(:key, :value) in (json as Map<String, Object?>? ?? const {}).entries)
          key: (value! as num).toDouble(),
      };
      _gone.addAll(lengths(json['gone']));
      for (final MapEntry(:key, :value)
          in (json['tape'] as Map<String, Object?>? ?? const {}).entries) {
        _onPages[key] = lengths(value);
      }
      books.removeWhere((book) => book.pages.isEmpty);
      for (final book in books) {
        book.decorated = !(await read(book.front)).isEmpty;
      }
      final open = books.firstWhere((book) => book.id == json['book'], orElse: () => books.first);
      book = open.id;
      page = open.pages.contains(json['page']) ? json['page']! as String : open.pages.first;
    } on Object {
      // Nothing there yet, or not to be read: a first book. The files of pages stay.
      if (await _index.exists()) {
        await _index.copy('${_index.path}.${DateTime.now().millisecondsSinceEpoch}');
      }
      anew = true;
      books.clear();
      _settle();
    }
  }

  Book get current => books.firstWhere((one) => one.id == book);
  int get pageCount => books.fold(0, (count, book) => count + book.pages.length);

  // One after another, so an older state never lands on top of a newer one.
  Future<void> _writing = Future.value();
  Future<void> _write(File file, Object? json) {
    final text = jsonEncode(json);
    return _next(() async {
      final fresh = File('${file.path}.new');
      await fresh.writeAsString(text, flush: true);
      await fresh.rename(file.path);
    });
  }

  Future<void> _next(Future<void> Function() work) {
    final written = _writing.then((_) => work());
    onWritten?.call();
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
          'color': book.cover.color.toARGB32(),
          'cover': book.cover.toJson(),
          'pages': book.pages,
          if (book.fresh) 'fresh': true,
        },
    ],
    'stickers': [
      for (final sticker in stickers) {'id': sticker.id, 'ratio': sticker.ratio},
    ],
    if (ownColours.value.isNotEmpty)
      'colours': [for (final one in ownColours.value) one.toARGB32()],
    if (stamps.isNotEmpty) 'stamps': stamps,
    'washi': [for (final one in washi) one.toJson()],
    if (tags.isNotEmpty)
      'tags': {
        for (final MapEntry(:key, :value) in tags.entries) key: [...value],
      },
    if (posts.isNotEmpty)
      'posts': {for (final MapEntry(:key, :value) in posts.entries) key: value.toJson()},
    'papers': [for (final one in papers) one.toJson()],
    'layouts': [
      for (final layout in layouts)
        {
          'id': layout.id,
          'name': layout.name,
          'size': [layout.size.width, layout.size.height],
          'things': [for (final thing in layout.things) thing.toJson()],
        },
    ],
    'book': book,
    'page': page,
    'gone': _gone,
    'tape': _onPages,
  });

  /// When [page] was last written; null when there's nothing on it yet.
  int? changedAt(String page) {
    final file = _leafFile(page);
    return file.existsSync() ? file.lastModifiedSync().millisecondsSinceEpoch : null;
  }

  /// How much of each roll is on [page], as it was last written.
  Map<String, double> tapeOn(String page) => _onPages[page] ?? const {};

  /// A new page at the end of [book], with [leaf] on it.
  Future<String> append(Book book, [Leaf leaf = const Leaf()]) async {
    final id = freshId();
    book.pages.add(id);
    await write(id, leaf);
    await save();
    return id;
  }

  /// When all that was given to be written is.
  Future<void> get written => _writing;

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
    _times[page] = (_times[page] ?? 0) + 1;
    for (final book in books) {
      if (book.front == page) book.decorated = !leaf.isEmpty;
    }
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

  /// A photo for a cover. The name it got.
  Future<String> addCover(List<int> bytes) async {
    final id = 'cover_${freshId()}';
    await stickerFile(id).writeAsBytes(bytes, flush: true);
    return id;
  }

  /// Another name or cover for [book].
  Future<void> dress(Book book, {required String name, required Cover cover}) async {
    final before = book.cover;
    book
      ..name = name
      ..cover = cover
      ..fresh = false;
    await save();
    await _dropCover(before, keep: cover);
  }

  /// Pictures of a cover are on that one book only, so they needn't stay.
  Future<void> _dropCover(Cover cover, {Cover? keep}) async {
    for (final id in [?cover.photo, ?cover.source]) {
      if (id == keep?.photo || id == keep?.source) continue;
      final file = stickerFile(id);
      if (await file.exists()) await file.delete();
    }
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
    final shown = [...?posts.remove(torn)?.pictures];
    for (final one in [...posts.entries]) {
      final left = one.value.without(torn);
      if (identical(left, one.value)) continue;
      posts[one.key] = left;
      shown.addAll(one.value.pictures.where((name) => !left.pictures.contains(name)));
    }
    if (from.pages.isEmpty) {
      books.length > 1 ? books.remove(from) : from.pages.add(freshId());
    }
    if (torn == page) {
      final next = books.contains(from) ? from : books.first;
      book = next.id;
      page = next.pages[math.min(index, next.pages.length - 1)];
    }
    await save();
    if (!books.contains(from)) {
      await _dropCover(from.cover);
      for (final MapEntry(:key, :value) in (_onPages.remove(from.front) ?? const {}).entries) {
        _gone[key] = (_gone[key] ?? 0) + value;
      }
      thumbs.forget(from.front);
      await save();
      final front = _leafFile(from.front);
      if (await front.exists()) await front.delete();
    }
    thumbs.forget(torn);
    await _forgetRecordings(torn);
    for (final file in [_leafFile(torn), ...shown.map(stickerFile)]) {
      if (await file.exists()) await file.delete();
    }
  }

  /// How much is left on [roll]; no end to it for an endless one, or with PRO. [open] is what's
  /// on the open page now, or on the one called [on].
  double left(String roll, {required Map<String, double> open, required bool pro, String? on}) {
    if (pro || endlessRolls.contains(roll)) return double.infinity;
    var used = (_gone[roll] ?? 0) + (open[roll] ?? 0);
    for (final MapEntry(:key, :value) in _onPages.entries) {
      if (key != (on ?? page)) used += value[roll] ?? 0;
    }
    return math.max(0, CanvasLimits.freeRoll - used);
  }

  /// A new one, or another look for one there is.
  Future<void> keepWashi(OwnWashi one) {
    final index = washi.indexWhere((other) => other.id == one.id);
    index < 0 ? washi.insert(0, one) : washi[index] = one;
    ownWashi[one.id] = one;
    if (index >= 0) thumbs.forget();
    return save();
  }

  /// A new one, or another look for one there is. [png] is its picture, if that's new.
  Future<void> keepPaper(PhotoPaper one, {List<int>? png}) async {
    if (png != null) await stickerFile(one.id).writeAsBytes(png, flush: true);
    final index = papers.indexWhere((other) => other.id == one.id);
    index < 0 ? papers.insert(0, one) : papers[index] = one;
    photoPapers[one.id] = one;
    if (index >= 0) thumbs.forget();
    await save();
  }

  /// Who can see [page], and what's said about it.
  Future<void> post(String page, Post now) async {
    final before = posts[page]?.pictures ?? const [];
    now.isNothing ? posts.remove(page) : posts[page] = now;
    await save();
    for (final id in before) {
      if (now.pictures.contains(id)) continue;
      final file = stickerFile(id);
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> keepLayout(Layout layout) {
    layouts.insert(0, layout);
    return save();
  }

  Future<void> dropLayout(Layout layout) {
    layouts.remove(layout);
    return save();
  }

  Future<CutSticker> addSticker(List<int> png, double ratio, {bool postage = false}) async {
    final sticker = CutSticker('${postage ? 'post_' : ''}${freshId()}', ratio);
    await stickerFile(sticker.id).writeAsBytes(png, flush: true);
    stickers.add(sticker);
    await save();
    return sticker;
  }

  Future<String> addStamp(List<int> png) async {
    final id = 'stamp_${freshId()}';
    await stickerFile(id).writeAsBytes(png, flush: true);
    stamps.insert(0, id);
    await save();
    return id;
  }

  /// Something someone else made, called [id] from now on (see [takenId]): [data] as they keep
  /// it, and its [pictures] by the names they have there.
  Future<void> addTaken(
    String kind,
    String id,
    Map<String, Object?> data,
    Map<String, List<int>> pictures,
  ) async {
    final names = {for (final name in pictures.keys) name: kind == 'washi' ? takenId(name) : id};
    for (final MapEntry(:key, :value) in pictures.entries) {
      await stickerFile(names[key]!).writeAsBytes(value, flush: true);
    }
    take(kind, id, {
      ...data,
      if (kind == 'washi') ...{
        'pictures': [for (final name in data['pictures']! as List<Object?>) names[name] ?? name],
        if (data['spots'] case final List<Object?> spots)
          'spots': [
            for (final spot in spots.cast<Map<String, Object?>>())
              {...spot, 'picture': names[spot['picture']] ?? spot['picture']},
          ],
      },
    });
    await save();
    arrived.value++;
  }

  /// Its picture stays, for the pages it's on.
  Future<void> dropStamp(String id) {
    stamps.remove(id);
    tags.remove('stamp:$id');
    return save();
  }

  /// A whole photo for on a page, as the file it came in. The name it got.
  Future<String> addPhoto(List<int> bytes) async {
    final id = 'photo_${freshId()}';
    await stickerFile(id).writeAsBytes(bytes, flush: true);
    return id;
  }

  /// [word] on the sticker or washi called [id], or off it if it had it.
  Future<void> tag(String id, String word) {
    final clean = cleanTag(word);
    if (clean.isEmpty) return Future.value();
    final all = tags.putIfAbsent(id, () => {});
    if (!all.remove(clean)) all.add(clean);
    if (all.isEmpty) tags.remove(id);
    return save();
  }

  /// Exactly [words] on what's called [id].
  Future<void> retag(String id, Iterable<String> words) {
    final clean = {
      for (final word in words)
        if (cleanTag(word) case final tag when tag.isNotEmpty) tag,
    };
    clean.isEmpty ? tags.remove(id) : tags[id] = clean;
    return save();
  }

  /// Every hashtag there is, the most used first.
  List<String> get knownTags {
    final used = <String, int>{};
    for (final tag in tags.values.expand((all) => all)) {
      used[tag] = (used[tag] ?? 0) + 1;
    }
    return [...used.keys]..sort((a, b) {
      final more = used[b]!.compareTo(used[a]!);
      return more != 0 ? more : a.compareTo(b);
    });
  }

  static String cleanTag(String word) {
    final clean = word.toLowerCase().replaceAll(RegExp(r'[#\s]'), '');
    return String.fromCharCodes(clean.runes.take(24));
  }

  /// Out of the sticker book. Its picture stays, for the pages it's on.
  Future<void> dropSticker(CutSticker sticker) {
    stickers.remove(sticker);
    tags.remove(sticker.id);
    return save();
  }
}
