import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueNotifier, VoidCallback, immutable, listEquals;
import 'package:path_provider/path_provider.dart';
import 'package:snailog_api/api_v1.dart' show Author, VisibilityEnum, VisibilityEnumUnknown;

import '../../i18n/tr.dart';
import 'colour_sheet.dart';
import 'hand.dart';
import 'plan_page.dart';
import 'planner.dart';
import 'recall.dart';
import 'recording.dart';
import 'rolls.dart' show OwnWashi, endlessRolls, ownWashi;
import 'things.dart';
import 'used.dart' show PageUse, madeAt;
import 'thumbs.dart';
import '../../core/json.dart';

part 'shelf_bin.dart';
part 'shelf_kept.dart';
part 'shelf_plans.dart';
part 'shelf_recalls.dart';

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

/// Paper made from a photo.
class PhotoPaper {
  const PhotoPaper({
    required this.id,
    required this.average,
    required this.strength,
    String? picture,
  }) : picture = picture ?? id;

  factory PhotoPaper.fromJson(Map<String, Object?> json) => PhotoPaper(
    id: json['id']! as String,
    picture: json['picture'] as String?,
    average: Color(json['average']! as int),
    strength: (json['strength']! as num).toDouble(),
  );

  final String id;

  /// What its picture is called: like the paper, until that got another one. Under a name it's
  /// always the same picture, as the server and other phones have it already.
  final String picture;

  /// The colour of the photo from afar.
  final Color average;

  /// How much of the photo is to be seen, 0 to 1.
  final double strength;

  static const under = Color(0xFFFFFDF7);

  Color get color => Color.lerp(under, average, strength)!;

  Map<String, Object?> toJson() => {
    'id': id,
    if (picture != id) 'picture': picture,
    'average': average.toARGB32(),
    'strength': strength,
  };
}

/// Those of the shelf that's open.
final Map<String, PhotoPaper> photoPapers = {};

/// Those of pages of others, while they're looked at.
final Map<String, PhotoPaper> othersPapers = {};

PhotoPaper? photoPaperOf(String? id) => photoPapers[id] ?? othersPapers[id];

/// The paper of a page.
class Paper {
  const Paper({
    this.color = const Color(0xFFFFFDF7),
    this.ruling = Ruling.dots,
    this.photo,
    this.gone = const {},
    this.since,
  });

  factory Paper.fromJson(Map<String, Object?> json) => Paper(
    color: Color(json['color'] as int? ?? 0xFFFFFDF7),
    ruling: Ruling.values.asNameMap()[json['ruling']] ?? Ruling.dots,
    photo: json['photo'] as String?,
    gone: {...(json['gone'] as List<Object?>? ?? const []).cast<String>()},
    since: DateTime.tryParse(json['since'] as String? ?? ''),
  );

  final Color color;
  final Ruling ruling;

  /// Of a page of a planner: the names of what someone took off it.
  final Set<String> gone;

  /// Of how the pages of a planner are set out: the first day that's so.
  final DateTime? since;

  /// The id of a [PhotoPaper], in place of the [color]; and the name of its picture.
  final String? photo;
  String? get picture => photoPaperOf(photo)?.picture ?? photo;

  /// As it looks from afar.
  Color get look => photoPaperOf(photo)?.color ?? color;

  bool get isDark => look.computeLuminance() < 0.3;

  Paper withColor(Color color) => Paper(color: color, ruling: ruling, gone: gone, since: since);
  Paper withPhoto(String photo) =>
      Paper(color: color, ruling: ruling, photo: photo, gone: gone, since: since);
  Paper withRuling(Ruling ruling) =>
      Paper(color: color, ruling: ruling, photo: photo, gone: gone, since: since);
  Paper without(Set<String> gone, {DateTime? since}) =>
      Paper(color: color, ruling: ruling, photo: photo, gone: gone, since: since ?? this.since);

  /// Whether it looks like [other].
  bool isLike(Paper other) =>
      color == other.color && ruling == other.ruling && photo == other.photo;

  Map<String, Object?> toJson() => {
    'color': color.toARGB32(),
    'ruling': ruling.name,
    'photo': ?photo,
    if (gone.isNotEmpty) 'gone': [...gone]..sort(),
    if (since case final since?) 'since': PageLabel.dayKey(since),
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

  /// How much of each roll is on it. What belongs to a planner doesn't come from one.
  Map<String, double> get tape {
    final used = <String, double>{};
    for (final thing in things) {
      if (thing is Tape && !isPlanned(thing.id)) {
        used[thing.roll] = (used[thing.roll] ?? 0) + thing.length;
      }
    }
    return used;
  }

  Map<String, Object?> toJson() => {
    'paper': paper.toJson(),
    'things': [for (final thing in things) thing.toJson()],
  };

  /// [toJson], encoded.
  String get text =>
      '{"paper":${jsonEncode(paper.toJson())},"things":[${things.map(textOf).join(',')}]}';
}

/// What's written down of [one], encoded. A thing never changes in place, so that's done once
/// for each: a page of hundreds of lines is kept every few seconds while someone draws.
String textOf(Thing one) => _onceTold(one, one.toJson);

final _told = Expando<String>();
String _onceTold(Object one, Object? Function() tell) => _told[one] ??= jsonEncode(tell());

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

/// Since when something is in the bin, and the book and the place in it where a page was.
class Thrown {
  const Thrown(this.at, {this.from, this.place = 0});

  final DateTime at;
  final String? from;
  final int place;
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
    this.thrown,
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

  /// In the bin, if it's there. A page that was thrown away is there in a book of its own, so
  /// all that belongs to it goes on as before, here and on the server.
  Thrown? thrown;
  bool get isOnePage => id.startsWith(pageMark);
  static const pageMark = 'thrown_';
}

/// What someone calls a page, and the day it's about if that's another than the one it was
/// begun on; and the page it was written in answer to.
class PageLabel {
  const PageLabel({this.name = '', this.day, this.tab, this.answers});

  factory PageLabel.fromJson(Map<String, Object?> json) => PageLabel(
    name: json['name'] as String? ?? '',
    day: DateTime.tryParse(json['day'] as String? ?? ''),
    tab: switch (json['tab']) {
      final String colour => PageTab(TabColour.named(colour), json['word'] as String? ?? ''),
      _ => null,
    },
    answers: json['answers'] as String?,
  );

  final String name;
  final DateTime? day;
  final PageTab? tab;

  /// The id of a page that came back (`recall.dart`).
  final String? answers;

  bool get isNothing => name.isEmpty && day == null && tab == null && answers == null;

  PageLabel but({String? name, DateTime? Function()? day, PageTab? Function()? tab}) => PageLabel(
    name: name ?? this.name,
    day: day == null ? this.day : day(),
    tab: tab == null ? this.tab : tab(),
    answers: answers,
  );

  PageLabel answering(String? page) => PageLabel(name: name, day: day, tab: tab, answers: page);

  Map<String, Object?> toJson() => {
    if (name.isNotEmpty) 'name': name,
    if (day case final day?) 'day': dayKey(day),
    if (tab case final tab?) ...{'tab': tab.colour.name, if (tab.word.isNotEmpty) 'word': tab.word},
    'answers': ?answers,
  };

  /// `2026-12-31`, wherever the phone is.
  static String dayKey(DateTime day) =>
      '${'${day.year}'.padLeft(4, '0')}-${'${day.month}'.padLeft(2, '0')}-'
      '${'${day.day}'.padLeft(2, '0')}';
}

/// The colours a tab comes in.
enum TabColour {
  red(Color(0xFFF28B7D)),
  yellow(Color(0xFFFFE27A)),
  green(Color(0xFFA5CF8E)),
  blue(Color(0xFF8FC7E0)),
  purple(Color(0xFFC0AEEB)),
  pink(Color(0xFFF5AFC6));

  const TabColour(this.color);
  final Color color;

  static TabColour named(Object? name) => values.asNameMap()[name] ?? red;
}

/// Sticks out above a page that matters, as in a book of paper. Not on the page: it isn't on
/// what's printed or shared either.
@immutable
class PageTab {
  const PageTab(this.colour, [this.word = '']);

  /// As long as [word] can be.
  static const longest = 20;

  final TabColour colour;

  /// A word or two on it, or nothing.
  final String word;

  @override
  bool operator ==(Object other) =>
      other is PageTab && other.colour == colour && other.word == word;

  @override
  int get hashCode => Object.hash(colour, word);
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

/// Who can see a page, and what's said about it there.
class Post {
  const Post({
    this.sight = VisibilityEnum.private,
    this.people = const [],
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
    sight: json['public'] as bool? ?? false
        ? VisibilityEnum.public
        : switch (VisibilityEnum.fromJson(json['sight'] as String? ?? '')) {
            // From a newer app: nobody else sees it, rather than somebody it isn't for.
            VisibilityEnumUnknown() => VisibilityEnum.private,
            final some => some,
          },
    people: [
      for (final one in json['people'] as List<Object?>? ?? const [])
        if (one case {'handle': final String handle})
          Author(handle: handle, name: one['name'] as String? ?? '', avatar: null),
    ],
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

  /// Who it's for, the same choice as for what's made on paper.
  final VisibilityEnum sight;

  /// Whom I chose, when it's for chosen people. Once it was shown, who was let in since is with
  /// the server (`guestsProvider`): who's added here or taken off is added or taken off there.
  final List<Author> people;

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

  bool get isForOthers => sight != VisibilityEnum.private;

  /// Others see it, or it's on its way to them.
  bool get isShown => isForOthers && creation != null;
  bool get isNothing =>
      !isForOthers && people.isEmpty && words.isEmpty && tags.isEmpty && creation == null;

  /// Of the pages, as far as they were made.
  List<String> get names => [
    for (final name in [photo, for (final one in more) one.photo])
      if (name != null && name.startsWith(mark)) name,
  ];

  List<String> get pictures => [
    for (final name in names) ...[name, '$name$small', if (used.isNotEmpty) '$name$swatches'],
  ];

  Post but({
    VisibilityEnum? sight,
    List<Author>? people,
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
    sight: sight ?? this.sight,
    people: people ?? this.people,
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
    if (sight == VisibilityEnum.public)
      'public': true
    else if (isForOthers)
      'sight': sight.toJson(),
    if (people.isNotEmpty)
      'people': [
        for (final one in people) {'handle': one.handle, 'name': one.name},
      ],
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

  /// Books, and single pages in one of their own, that were thrown away: see `shelf_bin.dart`.
  final List<Book> bin = [];

  /// Pages that are gone for good, as long as the server hasn't heard of it.
  final Set<String> burnt = {};

  /// What pages are called, by their id.
  final Map<String, PageLabel> labels = {};

  /// The days pages come back on, by their own id (`shelf_recalls.dart`).
  final Map<String, Recall> recalls = {};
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

  /// What's planned, in all the planners there are (`shelf_plans.dart`).
  final Plans plans = Plans();

  /// Pages of planners that something was changed for, and that still have to be set out anew.
  final Set<String> stale = {};

  /// The pages of planners were set out by an app that did it otherwise.
  bool _laidBefore = false;

  /// What was taken off a page while it was being decorated, to be there again as it was.
  final Map<String, PlanEntry> _letGo = {};
  Future<bool>? _renewing;

  /// The page that was open last is being kept.
  Future<void> atWork = Future.value();

  /// Pages that aren't private, or weren't, by their id. More in `showing.dart`.
  final Map<String, Post> posts = {};

  /// Of each post what its pictures were made of the last time, to know which have to be made
  /// anew; null until it's read. Those that couldn't be made are tried again when something
  /// came in.
  Map<String, String>? shownOf;
  final Map<String, (String, int)> notShown = {};
  File get shownFile => File('${_folder.path}/shown.json');
  Future<void>? showing;
  bool showAgain = false;

  /// Pages with something on them that only a newer app can read: what others see of them is
  /// made there.
  Set<String> strange = const {};

  /// The page last open.
  String book = '';
  String page = '';

  /// What went on pages that were torn out: used up all the same.
  final Map<String, double> _gone = {};

  /// How often each page was written since the app started.
  final Map<String, int> _times = {};

  /// What's on each page of every roll, so not every page has to be read to know; and of each
  /// roll on all of them together, once that was asked.
  final Map<String, Map<String, double>> _onPages = {};
  Map<String, double>? _onAll;

  void _usedOn(String page, Map<String, double>? tape) {
    tape == null ? _onPages.remove(page) : _onPages[page] = tape;
    _onAll = null;
  }

  /// The pages written last: they're asked for again and again while someone is at them.
  final Map<String, Leaf> _fresh = {};
  static const _mostFresh = 3;

  /// When each page was last written, null for never; as far as that was asked.
  final Map<String, int?> _stamps = {};

  /// Pictures that are on this phone, as far as that was asked.
  final Set<String> _pictures = {};

  /// Pages that are on the server and still have to come: they look empty until then.
  Set<String> coming = const {};

  /// Gets one of [coming] now, for somebody who opens it.
  Future<void> Function(String page)? onComing;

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

  /// Where the journals are of who is signed in.
  static Future<String> get place => _place();

  /// The account they were of is gone for good, and they go with it.
  static Future<void> erase(String place) async {
    _shelves.remove(place)?.ignore();
    final folder = Directory(place);
    if (await folder.exists()) await folder.delete(recursive: true);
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

  /// Whose washi, paper and colours are the ones that are painted with.
  static Shelf? _last;
  bool get isOpen => identical(_last, this);

  static Future<Shelf> _openIn(Directory place) async {
    await place.create(recursive: true);
    final shelf = Shelf._(place);
    shelf.plans.isHere = (planner) => shelf.books.any((book) => book.id == planner);
    await shelf._read();
    _last = shelf;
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

  /// Rings when something that's planned changed, wherever that was done.
  final ValueNotifier<int> planned = ValueNotifier(0);

  /// Told of everything that's written, and of a page that's put down.
  VoidCallback? onWritten;

  /// Gets the picture called this from the server, for a page that needs it now.
  Future<bool> Function(String id)? onMissing;

  /// The pages that someone has in hand right now.
  final Map<String, int> _held = {};
  bool get inHand => _held.isNotEmpty;

  bool holds(String page) => _held.containsKey(page);

  void hold(String page) => _held[page] = (_held[page] ?? 0) + 1;
  void release(String page) {
    final others = (_held.remove(page) ?? 1) - 1;
    if (others > 0) _held[page] = others;
    if (stale.isNotEmpty) unawaited(renewStale().onError((_, _) => false));
    onWritten?.call();
  }

  /// Nothing was here yet, or nothing that could be read.
  bool anew = false;

  /// Its pages in small.
  late final Thumbs thumbs = Thumbs(this, _folder);

  File get _index => File('${_folder.path}/shelf.json');
  File _leafFile(String page) => File('${_folder.path}/page_$page.json');
  File pageFile(String page) => _leafFile(page);

  /// What's written on the pages, to find them by (`finding.dart`).
  File get wordsFile => File('${_folder.path}/words.json');

  /// How pages were made (`recording.dart`): a file for each piece, those that are still being
  /// written, and what was on each page at the end of its last one.
  File recordingFile(String key) => File('${_folder.path}/recording_$key.gz');
  File get recordedFile => File('${_folder.path}/recorded.json');
  final Set<String> recording = {};
  final Map<String, String> recordedMarks = {};

  /// The pieces that are on this phone.
  final Set<String> pieces = {};

  /// The seconds someone was at each piece; and at each page, once that was asked.
  final Map<String, int> times = {};
  Map<String, int>? timesOnPages;
  File get timesFile => File('${_folder.path}/times.json');

  /// Recordings are written one after the other: two may be for the same file.
  Future<void> keeping = Future.value();

  Future<void> _forgetRecordings(String page) async {
    recordedMarks.remove(page);
    times.removeWhere((key, _) => pageOfPiece(key) == page);
    timesOnPages = null;
    for (final key in recordedPieces(page)) {
      pieces.remove(key);
      await _delete(recordingFile(key));
    }
  }

  static Future<void> _delete(File file) async {
    if (await file.exists()) await file.delete();
  }

  File stickerFile(String id) => File('${_folder.path}/sticker_$id.png');

  /// Whether the picture called [id] is on this phone. There can be thousands, and every round
  /// of the sync asks for all of them: the phone itself is only asked for those that weren't.
  bool has(String id) {
    if (_pictures.contains(id)) return true;
    if (!stickerFile(id).existsSync()) return false;
    _pictures.add(id);
    return true;
  }

  Future<void> dropPicture(String id) {
    _pictures.remove(id);
    return _delete(stickerFile(id));
  }

  /// What's in the folder: looked at once, and known from then on.
  Future<void> _look() async {
    await for (final one in _folder.list()) {
      final name = one.uri.pathSegments.last;
      if (name.startsWith('thumb_')) thumbs.found(name);
      if (pieceNamed(name) case final piece?) pieces.add(piece);
      if (Hands.isOne(name)) _hands.add(name);
      if (name.startsWith('sticker_') && name.endsWith('.png')) {
        _pictures.add(name.substring('sticker_'.length, name.length - '.png'.length));
      }
    }
  }

  /// The files with handwriting there were when it was opened.
  final List<String> _hands = [];

  Future<void> _read() async {
    Hands.folder = _folder;
    await _look();
    await _readPlans();
    try {
      if (recordedFile.existsSync()) {
        final marks = jsonOf(await recordedFile.readAsBytes()) as Map<String, Object?>;
        recordedMarks.addAll(marks.cast());
      }
    } on Object {
      // Each page is written down anew then.
    }
    try {
      if (timesFile.existsSync()) {
        times.addAll((jsonOf(await timesFile.readAsBytes()) as Map<String, Object?>).cast());
      }
    } on Object {
      // The server knows them too.
    }
    try {
      final json = jsonOf(await _index.readAsBytes()) as Map<String, Object?>;
      Book bookOf(Object? one) {
        final book = one! as Map<String, Object?>;
        return Book(
          id: book['id']! as String,
          name: book['name']! as String,
          size: BookSize.values.asNameMap()[book['size']] ?? BookSize.a5,
          cover: Cover.fromJson(
            book['cover'] as Map<String, Object?>? ?? const {},
            Color(book['color']! as int),
          ),
          pages: [...(book['pages']! as List<Object?>).cast<String>()],
          fresh: book['fresh'] == true,
          thrown: switch (book['thrown']) {
            final int at => Thrown(
              DateTime.fromMillisecondsSinceEpoch(at),
              from: book['from'] as String?,
              place: book['place'] as int? ?? 0,
            ),
            _ => null,
          },
        );
      }

      books.addAll((json['books']! as List<Object?>).map(bookOf));
      bin.addAll((json['bin'] as List<Object?>? ?? const []).map(bookOf));
      if (_laidBefore) stale.addAll(_pagesFor(const [(null, null)]));
      burnt.addAll((json['burnt'] as List<Object?>? ?? const []).cast());
      for (final MapEntry(:key, :value)
          in (json['labels'] as Map<String, Object?>? ?? const {}).entries) {
        labels[key] = PageLabel.fromJson(value! as Map<String, Object?>);
      }
      for (final MapEntry(:key, :value)
          in (json['recalls'] as Map<String, Object?>? ?? const {}).entries) {
        recalls[key] = Recall.fromJson(key, value! as Map<String, Object?>);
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
      for (final book in [...books, ...bin]) {
        book.decorated = !(await read(book.front)).isEmpty;
      }
      final open = books.firstWhere((book) => book.id == json['book'], orElse: () => books.first);
      book = open.id;
      page = open.pages.contains(json['page']) ? json['page']! as String : open.pages.first;
      if (journals.isEmpty) _settle();
    } on Object {
      // Nothing there yet, or not to be read: a first book. The files of pages stay.
      if (await _index.exists()) {
        await _index.copy('${_index.path}.${DateTime.now().millisecondsSinceEpoch}');
      }
      anew = true;
      books.clear();
      bin.clear();
      _settle();
    }
  }

  Book get current => books.firstWhere((one) => one.id == book);
  int get pageCount => books.fold(0, (count, book) => count + book.pages.length);

  // One after another, so an older state never lands on top of a newer one.
  Future<void> _writing = Future.value();

  static Future<void> _keepText(File file, String text) async {
    final fresh = File('${file.path}.new');
    await fresh.writeAsString(text, flush: true);
    await fresh.rename(file.path);
  }

  Future<void> _next(Future<void> Function() work) {
    final written = _writing.then((_) => work());
    onWritten?.call();
    // One that fails (a full phone) doesn't hold up the next.
    _writing = written.then((_) {}, onError: (Object _) {});
    return written;
  }

  /// What was written last of the books and all that's on the shelf.
  String? _saved;

  /// It's asked after everything that's done to a page, and mostly there's nothing new.
  Future<void> save() {
    final planned = _savePlans();
    final text = _text;
    if (text == _saved) return planned ?? _writing;
    _saved = text;
    return _next(() async {
      try {
        await _keepText(_index, text);
      } on Object {
        _saved = null;
        rethrow;
      }
    });
  }

  /// All of it, encoded. What never changes in place (what others see of a page, say) is told
  /// once: with hundreds of pages in the feed that's most of it.
  String get _text {
    final text = StringBuffer();
    void put(String name, String value) => text
      ..write(text.isEmpty ? '{' : ',')
      ..write('"$name":$value');
    String list(Iterable<String> all) => '[${all.join(',')}]';
    String map<T>(Map<String, T> all, String Function(T one) tell) => [
      '{',
      [for (final one in all.entries) '${jsonEncode(one.key)}:${tell(one.value)}'].join(','),
      '}',
    ].join();

    Map<String, Object?> bookData(Book book) => {
      'id': book.id,
      'name': book.name,
      'size': book.size.name,
      'color': book.cover.color.toARGB32(),
      'cover': book.cover.toJson(),
      'pages': book.pages,
      if (book.fresh) 'fresh': true,
      ...Moving.thrownData(book),
    };
    put('books', jsonEncode([for (final book in books) bookData(book)]));
    if (bin.isNotEmpty) put('bin', jsonEncode([for (final book in bin) bookData(book)]));
    if (burnt.isNotEmpty) put('burnt', jsonEncode([...burnt]));
    if (labels.isNotEmpty) put('labels', map(labels, (one) => _onceTold(one, one.toJson)));
    if (recalls.isNotEmpty) put('recalls', map(recalls, (one) => _onceTold(one, one.toJson)));
    put(
      'stickers',
      list([
        for (final one in stickers) _onceTold(one, () => {'id': one.id, 'ratio': one.ratio}),
      ]),
    );
    if (ownColours.value.isNotEmpty) {
      put('colours', jsonEncode([for (final one in ownColours.value) one.toARGB32()]));
    }
    if (stamps.isNotEmpty) put('stamps', jsonEncode(stamps));
    put('washi', list([for (final one in washi) _onceTold(one, one.toJson)]));
    if (tags.isNotEmpty) put('tags', map(tags, (all) => jsonEncode([...all])));
    if (posts.isNotEmpty) put('posts', map(posts, (one) => _onceTold(one, one.toJson)));
    put('papers', list([for (final one in papers) _onceTold(one, one.toJson)]));
    put(
      'layouts',
      list([
        for (final one in layouts)
          _onceTold(
            one,
            () => {
              'id': one.id,
              'name': one.name,
              'size': [one.size.width, one.size.height],
              'things': [for (final thing in one.things) thing.toJson()],
            },
          ),
      ]),
    );
    put('book', jsonEncode(book));
    put('page', jsonEncode(page));
    put('gone', jsonEncode(_gone));
    put('tape', map(_onPages, (one) => _onceTold(one, () => one)));
    text.write('}');
    return '$text';
  }

  /// When [page] was last written; null when there's nothing on it yet. Another number each
  /// time.
  int? changedAt(String page) {
    if (_stamps.containsKey(page)) return _stamps[page];
    return _stamps[page] = _stampOf(_leafFile(page).statSync());
  }

  static int? _stampOf(FileStat file) =>
      file.type == FileSystemEntityType.notFound ? null : file.modified.millisecondsSinceEpoch;

  /// Finds out [changedAt] of every page, without holding up what's on the screen.
  Future<void> lookAtPages() async {
    final waiting = [
      for (final page in allPages)
        if (!_stamps.containsKey(page)) page,
    ];
    for (var from = 0; from < waiting.length; from += 50) {
      await Future.wait([
        for (final page in waiting.skip(from).take(50))
          _leafFile(page).stat().then((file) => _stamps.putIfAbsent(page, () => _stampOf(file))),
      ]);
    }
  }

  /// How much of each roll is on [page], as it was last written.
  Map<String, double> tapeOn(String page) => _onPages[page] ?? const {};

  /// [save], or else [back] to how it was: so it isn't there twice when it's tried again.
  Future<void> _saveOr(VoidCallback back) async {
    try {
      await save();
    } on Object {
      back();
      rethrow;
    }
  }

  /// A new page at the end of [book], with [leaf] on it.
  Future<String> append(Book book, [Leaf leaf = const Leaf()]) async =>
      (await _bind(book, book.pages.length, [leaf])).single;

  /// Pages with [leaves] on them in [book], from the place [at] on. All of them, or none when
  /// there's no room on the phone.
  Future<List<String>> _bind(Book book, int at, List<Leaf> leaves) async {
    final ids = [for (final _ in leaves) freshId()];
    book.pages.insertAll(at, ids);
    try {
      for (final (index, id) in ids.indexed) {
        await write(id, leaves[index]);
      }
      await save();
    } on Object {
      book.pages.removeWhere(ids.contains);
      for (final id in ids) {
        _usedOn(id, null);
        unawaited(_next(() => _dropLeaf(id)).onError((_, _) {}));
      }
      rethrow;
    }
    return ids;
  }

  /// When all that was given to be written is.
  Future<void> get written => _writing;

  Future<Leaf> read(String page) async {
    if (_fresh[page] case final leaf?) return leaf;
    await _writing;
    final file = _leafFile(page);
    if (!await file.exists()) return const Leaf();
    try {
      return Leaf.fromJson(jsonOf(await file.readAsBytes()) as Map<String, Object?>);
    } on Object {
      // Not to be read: put aside, so an empty page doesn't land on top of it.
      await file.copy('${file.path}.${DateTime.now().millisecondsSinceEpoch}');
      return const Leaf();
    }
  }

  Future<void> write(String page, Leaf leaf) {
    _usedOn(page, leaf.tape);
    _times[page] = (_times[page] ?? 0) + 1;
    _fresh
      ..remove(page)
      ..[page] = leaf;
    if (_fresh.length > _mostFresh) _fresh.remove(_fresh.keys.first);
    for (final book in [...books, ...bin]) {
      if (book.front == page) book.decorated = !leaf.isEmpty;
    }
    final (file, text) = (_leafFile(page), leaf.text);
    return _next(() async {
      final before = changedAt(page);
      try {
        await _keepText(file, text);
        var now = _stampOf(await file.stat());
        if (now == before && now != null) {
          // Written twice within a tick of the clock.
          await file.setLastModified(DateTime.fromMillisecondsSinceEpoch(++now));
        }
        _stamps[page] = now;
      } on Object {
        _fresh.remove(page); // a full phone: what's on it is what was there before
        rethrow;
      }
    });
  }

  /// Not one of the pages any more.
  Future<void> _dropLeaf(String page) {
    _fresh.remove(page);
    _stamps[page] = null;
    return _delete(recallFile(page)).then((_) => _delete(_leafFile(page)));
  }

  /// New pages with [leaves] on them, after the one that's open. The ids they got.
  Future<List<String>> insert(List<Leaf> leaves) =>
      _bind(current, current.pages.indexOf(page) + 1, leaves);

  Future<void> addBook(Book added) {
    final (wasBook, wasPage) = (book, page);
    books.add(added);
    book = added.id;
    page = added.pages.first;
    return _saveOr(() {
      books.remove(added);
      book = wasBook;
      page = wasPage;
    });
  }

  /// A photo for a cover. The name it got.
  Future<String> addCover(List<int> bytes) async {
    final id = 'cover_${freshId()}';
    await keepPicture(id, bytes);
    return id;
  }

  /// Never half of it, whatever happens to the app in the middle.
  Future<void> keepPicture(String id, List<int> bytes) async {
    final file = stickerFile(id);
    final fresh = File('${file.path}.new');
    await fresh.writeAsBytes(bytes, flush: true);
    await fresh.rename(file.path);
    _pictures.add(id);
  }

  /// Another name or cover for [book].
  Future<void> dress(Book book, {required String name, required Cover cover}) async {
    final before = book.cover;
    final renamed = book.name != name;
    book
      ..name = name
      ..cover = cover
      ..fresh = false;
    if (renamed) _gatheredAnew(book.id);
    await save();
    if (renamed) _renewSoon();
    await _dropCover(before, keep: cover);
  }

  /// A page in small, for when the phone says that it's back.
  File recallFile(String page) => File('${_folder.path}/back_$page.png');

  /// Pictures of a cover are on that one book only, so they needn't stay.
  Future<void> _dropCover(Cover cover, {Cover? keep}) async {
    for (final id in [?cover.photo, ?cover.source]) {
      if (id == keep?.photo || id == keep?.source) continue;
      await dropPicture(id);
    }
  }

  /// The washi on [page] goes with it.
  void _throwAway(String page) {
    for (final MapEntry(:key, :value) in tapeOn(page).entries) {
      _gone[key] = (_gone[key] ?? 0) + value;
    }
    _usedOn(page, null);
  }

  /// How much is left on [roll]; no end to it for an endless one, or with PRO. [open] is what's
  /// on the open page now, or on the one called [on].
  double left(String roll, {required Map<String, double> open, required bool pro, String? on}) {
    if (pro || endlessRolls.contains(roll)) return double.infinity;
    final all = _onAll ??= _sumOf(_onPages.values);
    final others = (all[roll] ?? 0) - (tapeOn(on ?? page)[roll] ?? 0);
    return math.max(0, CanvasLimits.freeRoll - (_gone[roll] ?? 0) - (open[roll] ?? 0) - others);
  }

  static Map<String, double> _sumOf(Iterable<Map<String, double>> all) {
    final sum = <String, double>{};
    for (final one in all) {
      one.forEach((roll, length) => sum[roll] = (sum[roll] ?? 0) + length);
    }
    return sum;
  }

  /// A new one, or another look for one there is.
  Future<void> keepWashi(OwnWashi one) {
    final index = washi.indexWhere((other) => other.id == one.id);
    final before = index < 0 ? null : washi[index];
    index < 0 ? washi.insert(0, one) : washi[index] = one;
    ownWashi[one.id] = one;
    _looksOtherwise(one.id);
    return _saveOr(() {
      _putBack(washi, one, before);
      before == null ? ownWashi.remove(one.id) : ownWashi[one.id] = before;
      _looksOtherwise(one.id);
    });
  }

  /// [now] couldn't be kept: what it was [before] is there again, if it was there at all.
  static void _putBack<T>(List<T> all, T now, T? before) {
    final place = all.indexOf(now);
    if (place < 0) return;
    before == null ? all.removeAt(place) : all[place] = before;
  }

  /// The pages with some of [roll] on them are drawn anew.
  void _looksOtherwise(String roll) {
    for (final MapEntry(key: page, value: tape) in _onPages.entries) {
      if (tape.containsKey(roll)) thumbs.forget(page);
    }
  }

  /// A new one, or another look for one there is. [png] is its picture, if that's new: it has a
  /// name of its own then.
  Future<void> keepPaper(PhotoPaper one, {List<int>? png}) async {
    if (png != null) await keepPicture(one.picture, png);
    final index = papers.indexWhere((other) => other.id == one.id);
    final before = index < 0 ? null : papers[index];
    index < 0 ? papers.insert(0, one) : papers[index] = one;
    photoPapers[one.id] = one;
    if (index >= 0) thumbs.forget();
    await _saveOr(() {
      _putBack(papers, one, before);
      before == null ? photoPapers.remove(one.id) : photoPapers[one.id] = before;
      if (before != null) thumbs.forget();
    });
  }

  /// Who can see [page], and what's said about it.
  Future<void> post(String page, Post now) async {
    final before = posts[page]?.pictures ?? const [];
    now.isNothing ? posts.remove(page) : posts[page] = now;
    await save();
    for (final id in before) {
      if (!now.pictures.contains(id)) await dropPicture(id);
    }
  }

  Future<void> keepLayout(Layout layout) {
    layouts.insert(0, layout);
    return _saveOr(() => layouts.remove(layout));
  }

  Future<void> dropLayout(Layout layout) {
    layouts.remove(layout);
    return save();
  }

  Future<CutSticker> addSticker(List<int> png, double ratio, {bool postage = false}) async {
    final sticker = CutSticker('${postage ? 'post_' : ''}${freshId()}', ratio);
    await keepPicture(sticker.id, png);
    stickers.add(sticker);
    await _saveOr(() => stickers.remove(sticker));
    return sticker;
  }

  Future<String> addStamp(List<int> png) async {
    final id = 'stamp_${freshId()}';
    await keepPicture(id, png);
    stamps.insert(0, id);
    await _saveOr(() => stamps.remove(id));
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
      await keepPicture(names[key]!, value);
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
    tidy();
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
    await keepPicture(id, bytes);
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
