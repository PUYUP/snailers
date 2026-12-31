import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../i18n/dates.dart';
import '../../theme/app_theme.dart';
import '../../ui/packs/motif.dart';
import '../../ui/packs/pack.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../stats/stats_words.dart' show spentTime;
import 'book_choice.dart';
import '../../i18n/tr.dart';
import '../../ui/net_picture.dart';

/// A page, A5 upright. All its sizes are of this, on the screen and on paper.
const bookPageSize = Size(300, 426);

const _margin = 24.0;
const _inside = 300 - _margin * 2;
const _quietInk = Color(0xFF5B4F46);

/// One page of a book.
@immutable
class BookLeaf {
  const BookLeaf({
    required this.child,
    this.paper = _white,
    this.pack,
    this.number,
    this.dots = true,
  });

  static const _white = Color(0xFFFFFDF7);

  final Widget child;
  final Color paper;

  /// Whose paper it is, in place of [paper].
  final WashiPack? pack;

  /// Printed at the outer edge; none on the covers.
  final int? number;
  final bool dots;
}

/// Small versions of the photos, for pages shown as small as a stamp.
class BookThumbs extends InheritedWidget {
  const BookThumbs({required super.child, super.key});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BookThumbs>() != null;

  @override
  bool updateShouldNotify(BookThumbs old) => false;
}

/// [leaf] at its own size. The same in the dark: it's paper.
class BookPageView extends StatelessWidget {
  const BookPageView(this.leaf, {super.key});

  final BookLeaf leaf;

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: Theme(
      data: AppTheme.onPaper(context),
      child: Builder(
        builder: (context) {
          final pack = leaf.pack;
          final number = leaf.number;
          return DefaultTextStyle(
            style: _plain(context),
            child: PackScope(
              pack: pack ?? WashiPack.everyday,
              child: SizedBox.fromSize(
                size: bookPageSize,
                child: ClipRect(
                  child: ColoredBox(
                    color: pack?.paperOf(context) ?? leaf.paper,
                    child: CustomPaint(
                      painter: pack != null
                          ? FaintMotif(pack, step: 62, strength: 0.1)
                          : PaperPrintPainter(leaf.dots ? PaperPrint.dots : PaperPrint.plain),
                      child: Stack(
                        children: [
                          Positioned.fill(child: leaf.child),
                          if (number != null)
                            Positioned(
                              bottom: 13,
                              left: number.isEven ? 20 : null,
                              right: number.isOdd ? 20 : null,
                              child: Text('$number', style: _small(context)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// What can be read on a cover of that colour.
Color _inkOn(Color cover) => cover.computeLuminance() < 0.24 ? BookLeaf._white : AppTheme.ink;

TextStyle _plain(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium!
        .copyWith(fontSize: 12, height: 1.55, letterSpacing: 0, color: AppTheme.ink);

TextStyle _small(BuildContext context) =>
    _plain(context).copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: _quietInk);

TextStyle _hand(double size) =>
    AppTheme.handwritten(fontSize: size, height: 1.05, color: AppTheme.ink);

/// Every page of the book, the covers with it. Call it where the theme is that of paper.
List<BookLeaf> layBook(
  BuildContext context, {
  required BookSpan span,
  required List<BookCreation> creations,
  required BookChoices choices,
  required String maker,
}) =>
    layBookInSteps(context, span: span, creations: creations, choices: choices, maker: maker).last;

/// The same, a creation at a time: the pages so far, and in the end all of them. Every one
/// is measured, and a year of hundreds takes a while.
Iterable<List<BookLeaf>> layBookInSteps(
  BuildContext context, {
  required BookSpan span,
  required List<BookCreation> creations,
  required BookChoices choices,
  required String maker,
}) sync* {
  final leaves = <BookLeaf>[];
  void add(Widget child, {WashiPack? pack}) =>
      leaves.add(BookLeaf(child: child, pack: pack, number: leaves.length + 1));

  leaves.add(bookCover(span: span, creations: creations, choices: choices, maker: maker));
  final byMonth = <int, List<BookCreation>>{};
  for (final creation in creations) {
    byMonth.putIfAbsent(creation.publishedAt.toLocal().month, () => []).add(creation);
  }
  final wholeYear = span.month == null;
  // Filled in once it's known where the months begin.
  if (wholeYear) add(const SizedBox.shrink());
  if (wholeYear && choices.numbers) add(_Numbers(creations: creations, what: tr('my year')));
  final starts = <int, int>{};
  for (final MapEntry(key: month, value: made) in byMonth.entries) {
    starts[month] = leaves.length + 1;
    add(_MonthOpener(month: month, made: made));
    if (!wholeYear && choices.numbers) add(_Numbers(creations: made, what: tr('my month')));
    for (final creation in made) {
      for (final page in _pagesOf(context, creation, choices)) {
        add(page, pack: WashiPack.of(creation.pack));
      }
      yield leaves;
    }
  }
  if (wholeYear) {
    leaves[1] = BookLeaf(
      number: 2,
      child: _Contents(year: span.year, made: byMonth, starts: starts),
    );
  }
  // The back is the outside of a sheet.
  if (leaves.length.isEven) add(const _Notes());
  leaves.add(
    BookLeaf(
      paper: choices.cover,
      dots: false,
      child: _Back(maker: maker, ink: _inkOn(choices.cover)),
    ),
  );
  yield leaves;
}

BookLeaf bookCover({
  required BookSpan span,
  required List<BookCreation> creations,
  required BookChoices choices,
  required String maker,
}) => BookLeaf(
  paper: choices.cover,
  dots: false,
  child: _Cover(
    ink: _inkOn(choices.cover),
    span: span,
    maker: maker,
    creation: creations.where((one) => one.photos.isNotEmpty).lastOrNull,
  ),
);

List<Widget> _pagesOf(BuildContext context, BookCreation creation, BookChoices choices) {
  final moments = choices.live
      ? [
          for (final moment in creation.moments)
            if (moment.image != null || (choices.stories && moment.note.trim().isNotEmpty)) moment,
        ]
      : const <BookMoment>[];
  final live = moments.isNotEmpty;
  final others = [
    for (final photo in creation.photos.skip(1))
      if (!live || !photo.live) photo,
  ];
  final cover = creation.photos.firstOrNull;
  final said = choices.stories ? cover?.caption.trim() ?? '' : '';
  // On a print it's below the photo. One that fills the page has it in the story, unless
  // it's told among the moments already.
  final bleeds = live && cover != null;
  final story = [
    if (bleeds && !cover.live && said.isNotEmpty) said,
    if (choices.stories) creation.description.trim(),
  ].where((text) => text.isNotEmpty).join('\n\n');
  final minutes = creation.minutes;
  final head = _Head(
    title: creation.name,
    note: !live
        ? null
        : minutes > 0
        ? tr('Made live in {spentTime}', {'spentTime': spentTime(minutes)})
        : tr('Made live'),
  );
  final caption = bleeds ? '' : said;
  final captionHeight = caption.isEmpty
      ? 0.0
      : _heightOf(context, caption, _hand(_captionSize), maxLines: 2, width: 200);
  // The picture makes some room for a story that then fits on the same page.
  late _Picture picture;
  late _Text first;
  late List<_Text> rest;
  for (final less in const [0.0, 30.0, 60.0, 90.0, 0.0]) {
    picture = _Picture.of(
      cover,
      bleeds: bleeds,
      roomy: story.isEmpty,
      caption: captionHeight,
      less: less,
    );
    // What's under the picture and the title, above the date.
    final room =
        bookPageSize.height - picture.bottom - _gap - head.heightIn(context) - 6 - _bottomMargin;
    (first, rest) = _flow(context, story, room);
    if (rest.isEmpty) break;
  }
  return [
    if (live) ..._cameTogether(moments, words: choices.stories),
    _Story(creation: creation, picture: picture, head: head, story: first, caption: caption),
    for (final text in rest) _More(text: text),
    for (var i = 0; i < others.length; i += 4)
      _Photos(photos: others.skip(i).take(4).toList(), captions: choices.stories),
    if (choices.madeWith && creation.madeWith.isNotEmpty) ..._madeWith(creation.madeWith),
  ];
}

const _gap = 14.0;
const _captionSize = 16.0;
const _bottomMargin = 36.0;
const _fullPage = 426 - 40 - _bottomMargin;

double _heightOf(
  BuildContext context,
  String text,
  TextStyle style, {
  int? maxLines,
  double width = _inside,
}) {
  final painter = _painter(context, text, style, maxLines: maxLines)..layout(maxWidth: width);
  final height = painter.height;
  painter.dispose();
  return height;
}

TextPainter _painter(BuildContext context, String text, TextStyle style, {int? maxLines}) =>
    TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textHeightBehavior: DefaultTextHeightBehavior.maybeOf(context),
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
    );

typedef _Text = ({String words, double size});

/// A story of any length: as large as fits below the picture, or else the beginning of it
/// there and the rest on pages of its own. Not a word is left out.
(_Text, List<_Text>) _flow(BuildContext context, String story, double room) {
  if (story.isEmpty) return ((words: '', size: 12), const []);
  final style = _plain(context);
  for (final size in const [12.0, 11.0, 10.0]) {
    if (_heightOf(context, story, style.copyWith(fontSize: size)) <= room) {
      return ((words: story, size: size), const []);
    }
  }
  const size = 11.0;
  final small = style.copyWith(fontSize: size);
  final parts = <String>[];
  var left = story;
  while (left.isNotEmpty) {
    final height = parts.isEmpty ? room : _fullPage;
    final painter = _painter(context, left, small)..layout(maxWidth: _inside);
    if (painter.height <= height) {
      painter.dispose();
      parts.add(left);
      break;
    }
    // The last line that's all on this page.
    var end = 0;
    for (final line in painter.computeLineMetrics()) {
      final bottom = line.baseline + line.descent;
      if (bottom > height) break;
      end = painter
          .getLineBoundary(
            painter.getPositionForOffset(Offset(line.left, line.baseline - line.ascent / 2)),
          )
          .end;
    }
    painter.dispose();
    if (end == 0 && parts.isNotEmpty) end = left.length; // can't be: a page holds a line
    parts.add(left.substring(0, end).trimRight());
    left = left.substring(end).trimLeft();
  }
  return (
    (words: parts.first, size: size),
    [for (final part in parts.skip(1)) (words: part, size: size)],
  );
}

/// The title of a creation, as large as it can be, and under it a word on how it was made.
class _Head extends StatelessWidget {
  const _Head({required this.title, this.note});

  final String title;
  final String? note;

  (double, int) _fit(BuildContext context) {
    for (final (size, lines) in const [(33.0, 1), (26.0, 2)]) {
      final painter = _painter(context, title, _hand(size), maxLines: lines)
        ..layout(maxWidth: _inside);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      if (fits) return (size, lines);
    }
    return (20, 3);
  }

  double heightIn(BuildContext context) {
    final (size, lines) = _fit(context);
    return _heightOf(context, title, _hand(size), maxLines: lines) +
        (note == null ? 0 : _heightOf(context, note!, _small(context)) + 4);
  }

  @override
  Widget build(BuildContext context) {
    final (size, lines) = _fit(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, maxLines: lines, overflow: TextOverflow.ellipsis, style: _hand(size)),
        if (note case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(note, style: _small(context)),
          ),
      ],
    );
  }
}

/// Where the picture of a creation goes, and how large: a print held by tape, or for one
/// made live up to the edges of the page.
@immutable
class _Picture {
  const _Picture._({
    required this.photo,
    required this.size,
    required this.bleeds,
    this.caption = 0,
  });

  /// [caption]: how high the words below it are. [less]: how much lower than it could be.
  factory _Picture.of(
    BookPhoto? photo, {
    required bool bleeds,
    required bool roomy,
    required double caption,
    double less = 0,
  }) {
    final aspect = photo?.aspectRatio.toDouble() ?? 1.25;
    if (bleeds && photo != null) {
      return _Picture._(
        photo: photo,
        size: Size(300, (300 / aspect).clamp(200, 316 - less)),
        bleeds: true,
      );
    }
    return _Picture._(
      photo: photo,
      size: _within(aspect, 232, (roomy ? 272 : 200) - caption - less * 0.7),
      bleeds: false,
      caption: caption,
    );
  }

  final BookPhoto? photo;
  final Size size;
  final bool bleeds;
  final double caption;

  /// How far down the page it comes.
  double get bottom => bleeds ? size.height : 36 + 10 + size.height + caption + 18;
}

/// All of a photo of [aspect] in this much room; only very long ones lose something.
Size _within(double aspect, double width, double height) {
  final shape = aspect.clamp(0.6, 2.2);
  return shape > width / height ? Size(width, width / shape) : Size(height * shape, height);
}

/// A photo, or without one the creation's own washi.
class _Photo extends StatelessWidget {
  const _Photo({required this.image, required this.thumbnail, required this.size});

  _Photo.of(BookPhoto? photo, this.size) : image = photo?.image, thumbnail = photo?.thumbnail;

  final String? image;
  final String? thumbnail;
  final Size size;

  @override
  Widget build(BuildContext context) {
    // The small version has all that shows in a print this size.
    final small = BookThumbs.of(context) || size.longestSide <= 128;
    final url = small ? thumbnail : image;
    final blank = _Blank(size: size);
    return SizedBox.fromSize(
      size: size,
      child: url == null
          ? blank
          : Image(
              image: ResizeImage.resizeIfNeeded(
                // No sharper than it's printed.
                small ? null : 1500,
                null,
                pictureAt(context, url),
              ),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => blank,
              frameBuilder: (_, child, frame, sync) =>
                  sync || frame != null ? child : const ColoredBox(color: Color(0x142B211B)),
            ),
    );
  }
}

class _Blank extends StatelessWidget {
  const _Blank({required this.size});

  final Size size;

  @override
  Widget build(BuildContext context) {
    final pack = PackScope.of(context);
    final (motif, ink) = pack.stickers.first;
    return ColoredBox(
      color: pack.paperOf(context),
      child: Center(
        child: CustomPaint(
          size: Size.square(size.shortestSide * 0.42),
          painter: _MotifPainter(motif, ink),
        ),
      ),
    );
  }
}

class _MotifPainter extends CustomPainter {
  const _MotifPainter(this.motif, this.ink);

  final Motif motif;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / Motif.size);
    motif.paint(canvas, ink);
  }

  @override
  bool shouldRepaint(_MotifPainter old) => old.motif != motif || old.ink != ink;
}

/// A photo print, a little askew.
class _Print extends StatelessWidget {
  const _Print({required this.photo, required this.tilt, this.caption = '', this.edge = 5});

  final _Photo photo;

  /// In degrees.
  final double tilt;
  final String caption;

  /// The white around it.
  final double edge;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: tilt * math.pi / 180,
    child: Container(
      padding: EdgeInsets.fromLTRB(edge, edge, edge, caption.isEmpty ? edge * 1.7 : edge * 0.6),
      decoration: BoxDecoration(
        color: AppTheme.print,
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [
          BoxShadow(color: Color(0x294A301C), blurRadius: 12, offset: Offset(0, 5)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(2.5), child: photo),
          if (caption.isNotEmpty)
            SizedBox(
              width: photo.size.width,
              child: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: _hand(edge > 6 ? _captionSize : 14),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

Widget _tape(BuildContext context, int which, {required double width, double turn = -3}) {
  final tapes = PackScope.of(context).tapesOf(context);
  return Transform.rotate(
    angle: turn * math.pi / 180,
    child: PackStrip(tapes[which % tapes.length], width: width, height: width * 0.1 + 16),
  );
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.span,
    required this.maker,
    required this.creation,
    required this.ink,
  });

  final BookSpan span;
  final String maker;
  final BookCreation? creation;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final photo = creation?.photos.firstOrNull;
    final size = _within(photo?.aspectRatio.toDouble() ?? 1.1, 194, 206);
    final by = [
      if (span.month != null) '${span.year}',
      if (maker.isNotEmpty) tr('by {maker}', {'maker': maker}),
    ].join(', ');
    // Its tapes are those of the creation on it.
    return PackScope(
      pack: WashiPack.of(creation?.pack ?? ''),
      child: Builder(
        builder: (context) => Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 46,
              height: 244,
              child: Center(child: _Print(photo: _Photo.of(photo, size), tilt: -2.5, edge: 11)),
            ),
            Positioned(left: -26, top: 34, child: _tape(context, 0, width: 150, turn: -24)),
            Positioned(right: -34, top: 262, child: _tape(context, 1, width: 150, turn: -22)),
            Positioned(
              left: 16,
              right: 16,
              top: 306,
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(span.title, style: _hand(50).copyWith(color: ink)),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    by,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: _plain(context)
                        .copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: ink),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _creations(int count) =>
    count == 1 ? tr('1 creation') : tr('{count} creations', {'count': count});

/// The months of a year, each with the page it begins on.
class _Contents extends StatelessWidget {
  const _Contents({required this.year, required this.made, required this.starts});

  final int year;
  final Map<int, List<BookCreation>> made;
  final Map<int, int> starts;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(left: 20, top: 26, child: _tape(context, 0, width: 118)),
      Positioned(
        left: _margin,
        right: _margin,
        top: 62,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$year', style: _hand(46)),
            const SizedBox(height: 10),
            for (final MapEntry(key: month, value: creations) in made.entries)
              SizedBox(
                height: 22,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    SizedBox(width: 92, child: Text(monthNames[month - 1], style: _hand(20))),
                    Expanded(child: Text(_creations(creations.length), style: _small(context))),
                    Text(
                      '${starts[month]}',
                      style: _plain(context).copyWith(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

/// A month begins: all of it at a glance.
class _MonthOpener extends StatelessWidget {
  const _MonthOpener({required this.month, required this.made});

  final int month;
  final List<BookCreation> made;

  @override
  Widget build(BuildContext context) {
    final shown = made.take(12).toList();
    final columns = switch (shown.length) {
      <= 4 => 2,
      <= 9 => 3,
      _ => 4,
    };
    final rows = (shown.length / columns).ceil();
    const gap = 9.0;
    // What's left beside and below each, for the white around it.
    final size = Size(
      ((256 - gap * (columns - 1)) / columns).floorToDouble() - 10,
      math.min(92, 226 / rows - gap - 14),
    );
    final more = made.length - shown.length;
    return Stack(
      children: [
        Positioned(left: 20, top: 26, child: _tape(context, 0, width: 118)),
        Positioned(
          left: 22,
          right: 22,
          top: 62,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(monthNames[month - 1], style: _hand(50)),
              const SizedBox(height: 4),
              Text(_creations(made.length), style: _small(context).copyWith(fontSize: 13)),
              const SizedBox(height: 16),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final (index, creation) in shown.indexed)
                    PackScope(
                      pack: WashiPack.of(creation.pack),
                      child: _Print(
                        photo: _Photo.of(creation.photos.firstOrNull, size),
                        tilt: const [-2.0, 2.0, 1.5, -1.5, -1.0, 2.0][index % 6],
                      ),
                    ),
                ],
              ),
              if (more > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(tr('and {more} more', {'more': more}), style: _hand(20)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What it all adds up to: only of what's in the book, and never money.
class _Numbers extends StatelessWidget {
  const _Numbers({required this.creations, required this.what});

  final List<BookCreation> creations;
  final String what;

  @override
  Widget build(BuildContext context) {
    final minutes = creations.fold(0, (sum, one) => sum + one.minutes);
    final live = creations.where((one) => one.madeLive).length;
    var used = 0;
    final often = <String, (String, int)>{};
    for (final creation in creations) {
      for (final BookUse(:item, :quantity) in creation.madeWith) {
        used += quantity ?? 0;
        often[item.id] = (item.name, (often[item.id]?.$2 ?? 0) + 1);
      }
    }
    final most = often.values.toList()..sort((a, b) => b.$2.compareTo(a.$2));
    final tiles = [
      (
        '${creations.length}',
        creations.length == 1 ? tr('creation') : tr('creations'),
        AppTheme.sage,
      ),
      if (minutes > 0) (spentTime(minutes), tr('at the table'), AppTheme.butter),
      if (used > 0)
        ('$used', used == 1 ? tr('thing used') : tr('things used'), const Color(0xFFFBE3E2)),
      if (live > 0) ('$live', tr('made live'), AppTheme.lilac),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 32, 22, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(what, style: _hand(34)),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final (index, (number, words, color)) in tiles.indexed)
                Transform.rotate(
                  angle: const [-1.2, 1.0, 1.0, -1.0][index] * math.pi / 180,
                  child: Container(
                    width: 122,
                    height: 80,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            number,
                            maxLines: 1,
                            style: _plain(context).copyWith(
                              fontSize: 29,
                              height: 1.15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                            ),
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(words, maxLines: 1, style: _hand(19)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (most.isNotEmpty) ...[
            const SizedBox(height: 30),
            _tape(context, 3, width: 104, turn: -2),
            const SizedBox(height: 10),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: tr('Used most: '),
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextSpan(text: most.take(3).map((one) => one.$1).join(', ')),
                ],
              ),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: _plain(context).copyWith(fontSize: 13, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}

class _Story extends StatelessWidget {
  const _Story({
    required this.creation,
    required this.picture,
    required this.head,
    required this.story,
    required this.caption,
  });

  final BookCreation creation;
  final _Picture picture;
  final _Head head;
  final _Text story;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final at = creation.publishedAt.toLocal();
    final photo = _Photo.of(picture.photo, picture.size);
    return Stack(
      children: [
        if (picture.bleeds)
          Positioned(left: 0, top: 0, child: photo)
        else ...[
          Positioned(
            left: 0,
            right: 0,
            top: 36,
            child: Center(
              child: _Print(photo: photo, tilt: 1.2, edge: 10, caption: caption),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 22,
            child: Center(child: _tape(context, 0, width: 96)),
          ),
        ],
        if (picture.bleeds)
          Positioned(left: 20, top: picture.bottom - 15, child: _tape(context, 0, width: 128)),
        Positioned(
          left: _margin,
          right: _margin,
          top: picture.bottom + _gap,
          bottom: _bottomMargin,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              head,
              if (story.words.isNotEmpty) ...[
                const SizedBox(height: 6),
                Expanded(
                  child: Text(
                    story.words,
                    overflow: TextOverflow.clip,
                    style: _plain(context).copyWith(fontSize: story.size),
                  ),
                ),
              ],
            ],
          ),
        ),
        _OtherEdge(child: Text(dayOfMonth(context, at), style: _small(context))),
      ],
    );
  }
}

/// At the foot of the page, where its number isn't. The page puts the number on the outer
/// edge; this is in the middle of what's left, so it's right on either side.
class _OtherEdge extends StatelessWidget {
  const _OtherEdge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Positioned(left: 60, right: 60, bottom: 13, child: Center(child: child));
}

/// A story that goes on.
class _More extends StatelessWidget {
  const _More({required this.text});

  final _Text text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(_margin, 40, _margin, 0),
    child: Text(
      text.words,
      overflow: TextOverflow.clip,
      style: _plain(context).copyWith(fontSize: text.size),
    ),
  );
}

/// More of its photos, up to four.
class _Photos extends StatelessWidget {
  const _Photos({required this.photos, required this.captions});

  final List<BookPhoto> photos;
  final bool captions;

  @override
  Widget build(BuildContext context) {
    final (width, height, edge) = switch (photos.length) {
      1 => (232.0, 300.0, 10.0),
      2 => (204.0, 142.0, 7.0),
      _ => (112.0, 134.0, 5.0),
    };
    Widget print(int index) {
      final photo = photos[index];
      return _Print(
        photo: _Photo.of(photo, _within(photo.aspectRatio.toDouble(), width, height)),
        tilt: const [-1.6, 1.4, 1.2, -1.4][index],
        edge: edge,
        caption: captions ? photo.caption : '',
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 34),
      child: photos.length <= 2
          ? Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = 0; i < photos.length; i++)
                  Align(
                    alignment: Alignment(photos.length == 1 ? 0 : (i.isEven ? -0.6 : 0.6), 0),
                    child: print(i),
                  ),
              ],
            )
          : Column(
              children: [
                for (var row = 0; row < 2; row++)
                  Expanded(
                    child: Row(
                      children: [
                        for (var i = row * 2; i < row * 2 + 2; i++)
                          if (i < photos.length) Expanded(child: Center(child: print(i))),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Moments printed of one session. A long one has hundreds: these are then spread over all
/// of it, and the page says so.
const mostMoments = 16;

List<Widget> _cameTogether(List<BookMoment> moments, {required bool words}) {
  final all = moments.length;
  final shown = all <= mostMoments
      ? moments
      : [
          for (var i = 0; i < mostMoments; i++)
            moments[(i * (all - 1) / (mostMoments - 1)).round()],
        ];
  final each = shown.length <= 3 ? 3 : 4;
  return [
    for (var i = 0; i < shown.length; i += each)
      _CameTogether(
        moments: shown.skip(i).take(each).toList(),
        each: each,
        words: words,
        first: i == 0,
        last: i + each >= shown.length,
        note: all > shown.length && i + each >= shown.length
            ? tr('{length} of {all} moments', {'length': shown.length, 'all': all})
            : null,
      ),
  ];
}

class _CameTogether extends StatelessWidget {
  const _CameTogether({
    required this.moments,
    required this.each,
    required this.words,
    required this.first,
    required this.last,
    this.note,
  });

  final List<BookMoment> moments;

  /// How many a full page has.
  final int each;
  final bool words;
  final bool first;
  final bool last;
  final String? note;

  @override
  Widget build(BuildContext context) {
    const top = 86.0;
    final row = (426 - top - 40) / each;
    final box = Size(each == 3 ? 104 : 84, each == 3 ? 78 : 58);
    final clock = MaterialLocalizations.of(context);
    return Stack(
      children: [
        Positioned(
          left: 22,
          right: 22,
          top: 30,
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text(first ? tr('how it came together') : tr('and then'), style: _hand(33)),
          ),
        ),
        // The line runs on where there's more of it.
        Positioned(
          left: 30.5,
          top: first ? top + row / 2 : top - 18,
          bottom: last ? 426 - top - row * (moments.length - 0.5) : 34,
          child: const CustomPaint(size: Size(2, double.infinity), painter: _TrailPainter()),
        ),
        for (final (index, moment) in moments.indexed)
          Positioned(
            left: 22,
            right: 18,
            top: top + row * index,
            height: row,
            child: Row(
              children: [
                Container(
                  width: 19,
                  height: 19,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: AppTheme.print,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF84492A), width: 1.5),
                  ),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(color: Color(0xFFFFBB2C), shape: BoxShape.circle),
                  ),
                ),
                const SizedBox(width: 12),
                if (moment.image != null) ...[
                  _Print(
                    photo: _Photo(image: moment.image, thumbnail: moment.thumbnail, size: box),
                    tilt: const [-2.0, 2.0, -1.5, 1.5][index],
                    edge: 4,
                  ),
                  const SizedBox(width: 13),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        clock.formatTimeOfDay(TimeOfDay.fromDateTime(moment.at.toLocal())),
                        style: _small(context),
                      ),
                      if (words && moment.note.trim().isNotEmpty)
                        Text(
                          moment.note.trim(),
                          maxLines: each == 3 ? 4 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: _hand(moment.note.length > 40 ? 15 : (each == 3 ? 20 : 18)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (note case final note?) _OtherEdge(child: Text(note, style: _small(context))),
      ],
    );
  }
}

class _TrailPainter extends CustomPainter {
  const _TrailPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0xFFC9A98F)
      ..strokeWidth = 2;
    for (var y = 0.0; y < size.height; y += 8) {
      canvas.drawLine(Offset(1, y), Offset(1, math.min(y + 4.5, size.height)), line);
    }
  }

  @override
  bool shouldRepaint(_TrailPainter old) => false;
}

/// Everything it was made with: materials with a photo and how many, tools by name.
List<Widget> _madeWith(List<BookUse> uses) {
  final materials = [
    for (final use in uses)
      if (use.item.kind != KindEnum.durable) use,
  ];
  final tools = [
    for (final use in uses)
      if (use.item.kind == KindEnum.durable) use,
  ];
  // Only tools: then those have the photos.
  final listed = materials.isEmpty ? tools : materials;
  final named = materials.isEmpty ? const <BookUse>[] : tools;
  final each = listed.length <= 6 ? 6 : 14;
  return [
    for (var i = 0; i < listed.length; i += each)
      _MadeWith(
        uses: listed.skip(i).take(each).toList(),
        tight: listed.length > 6,
        tools: i + each >= listed.length ? [for (final use in named) use.item.name] : const [],
      ),
  ];
}

class _MadeWith extends StatelessWidget {
  const _MadeWith({required this.uses, required this.tight, required this.tools});

  final List<BookUse> uses;

  /// In two columns, smaller.
  final bool tight;
  final List<String> tools;

  @override
  Widget build(BuildContext context) {
    final tile = tight ? 30.0 : (uses.length > 4 ? 36.0 : 46.0);
    Widget row(int index) {
      final BookUse(:item, :quantity) = uses[index];
      return SizedBox(
        height: tile + (tight ? 6 : 12),
        child: Row(
          children: [
            Transform.rotate(
              angle: const [-4.0, 3.0, -2.0, 4.0][index % 4] * math.pi / 180,
              child: Container(
                width: tile,
                height: tile,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppTheme.print,
                  borderRadius: BorderRadius.circular(tile * 0.28),
                  boxShadow: const [
                    BoxShadow(color: Color(0x1A4A301C), blurRadius: 6, offset: Offset(0, 2)),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(tile * 0.22),
                  child: _Photo(
                    image: item.thumbnail,
                    thumbnail: item.thumbnail,
                    size: Size.square(tile),
                  ),
                ),
              ),
            ),
            SizedBox(width: tight ? 8 : 12),
            Expanded(
              child: Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _plain(context)
                    .copyWith(fontSize: tight ? 10 : 13, height: 1.25, fontWeight: FontWeight.w700),
              ),
            ),
            if (quantity != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  '$quantity×',
                  style: _plain(context)
                      .copyWith(fontSize: tight ? 10 : 13, fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
      );
    }

    final half = (uses.length / 2).ceil();
    return Padding(
      padding: const EdgeInsets.fromLTRB(_margin, 32, _margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('made with'), style: _hand(30)),
          const SizedBox(height: 14),
          if (tight)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                for (final (from, to) in [(0, half), (half, uses.length)])
                  Expanded(child: Column(children: [for (var i = from; i < to; i++) row(i)])),
              ],
            )
          else
            for (var i = 0; i < uses.length; i++) row(i),
          if (tools.isNotEmpty) ...[
            const SizedBox(height: 8),
            const DashedRule(),
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: tr('With '),
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextSpan(text: tools.join(', ')),
                ],
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: _plain(context).copyWith(height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}

/// An empty page before the back, where the sheets need one more.
class _Notes extends StatelessWidget {
  const _Notes();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(_margin, 32, _margin, 0),
    child: Text(tr('notes'), style: _hand(30)),
  );
}

class _Back extends StatelessWidget {
  const _Back({required this.maker, required this.ink});

  final String maker;
  final Color ink;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(right: -40, top: 40, child: _tape(context, 3, width: 170, turn: 24)),
      Positioned(
        left: 20,
        right: 20,
        top: 178,
        child: Column(
          children: [
            const Snail(width: 58),
            const SizedBox(height: 12),
            Text(
              maker.isEmpty ? tr('made slowly') : tr('made slowly, by {maker}', {'maker': maker}),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _hand(27).copyWith(color: ink),
            ),
          ],
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 26,
        child: Text(
          'snailog',
          textAlign: TextAlign.center,
          style: _plain(context).copyWith(fontWeight: FontWeight.w800, color: ink),
        ),
      ),
    ],
  );
}
