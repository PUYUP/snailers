import 'dart:math' as math;
import 'dart:ui';

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import 'paint.dart' show wordsSize;
import 'shelf.dart' show freshId;
import 'things.dart';

/// A page laid out ahead of time, to be filled in later.
enum Skeleton {
  empty,
  week,
  day,
  habits,
  month,
  recipe,
  meals,
  shopping,
  trip,
  films,
  books,
  mood,
  grateful,
  wishes,
  birthdays,
  expenses;

  String get label => switch (this) {
    empty => tr('Empty'),
    week => tr('Week'),
    day => tr('Day'),
    habits => tr('Habits'),
    month => tr('Month'),
    recipe => tr('Recipe'),
    meals => tr('Meals this week'),
    shopping => tr('Shopping list'),
    trip => tr('Our trip'),
    films => tr('Films to watch'),
    books => tr('Books I read'),
    mood => tr('My moods'),
    grateful => tr('Grateful for'),
    wishes => tr('Wish list'),
    birthdays => tr('Birthdays'),
    expenses => tr('Expenses'),
  };

  /// What's on a page of [size], in [ink]. All of it stays where it is while it's filled.
  List<Thing> build(Size size, Color ink) => [
    for (final thing in switch (this) {
      empty => const <Thing>[],
      week => _week(size, ink),
      day => _day(size, ink),
      habits => _habits(size, ink),
      month => _month(size, ink),
      recipe => _recipe(size, ink),
      meals => _meals(size, ink),
      shopping => _shopping(size, ink),
      trip => _trip(size, ink),
      films => _films(size, ink),
      books => _books(size, ink),
      mood => _mood(size, ink),
      grateful => _grateful(size, ink),
      wishes => _wishes(size, ink),
      birthdays => _birthdays(size, ink),
      expenses => _expenses(size, ink),
    })
      thing.marked(locked: true, printed: true),
  ];
}

const _onTint = Color(0xFF4A372A);
const _tints = [
  Color(0xFFF9C9C0),
  Color(0xFFFFE0A3),
  Color(0xFFD5E3C4),
  Color(0xFFC9E2E8),
  Color(0xFFD9D2EF),
  Color(0xFFF7CFDC),
  Color(0xFFFFD9B8),
];

Frame _box(double x, double y, double w, double h, {Color? line, Color? fill, double r = 1.6}) =>
    Frame(
      id: freshId(),
      pose: Pose(Offset(x + w / 2, y + h / 2)),
      size: Size(w, h),
      line: line,
      filled: fill,
      corner: r,
    );

Words _words(
  String text,
  double x,
  double y,
  double letters,
  Color color, {
  bool centered = false,
  String font = 'PlusJakartaSans',
  bool bold = false,
  double rows = 1.2,
}) {
  final style = WordStyle(
    font: font,
    size: letters,
    color: color,
    bold: bold,
    rows: rows,
    align: centered ? TextAlign.center : TextAlign.left,
  );
  final size = wordsSize(text, style);
  return Words(
    id: freshId(),
    text: text,
    style: style,
    pose: Pose(Offset(centered ? x : x + size.width / 2, y)),
    size: size,
  );
}

Ink _rules(List<(double, double, double, double)> lines, Color ink, [double size = 0.7]) =>
    Ink.drawn(freshId(), [
      for (final (x1, y1, x2, y2) in lines)
        Stroke(nib: Nib.rule, color: ink, size: size, points: [Offset(x1, y1), Offset(x2, y2)]),
    ]);

List<Thing> _title(String text, Size size, Color ink) {
  final title = _within(text, 14, 16, size.width - 24, 12, ink, font: 'Caveat', bold: true);
  // Room for a date, as much as the title leaves.
  final from = math.max(size.width - 54, title.bounds.right + 4);
  return [
    title,
    if (from < size.width - 24) _rules([(from, 20, size.width - 10, 20)], ink),
  ];
}

List<Thing> _tag(String text, double x, double y, double w, Color tint) => [
  _box(x, y, w, 7, fill: tint, r: 3.5),
  _within(text, x + w / 2, y + 3.5, w - 5, 3.6, _onTint, centered: true),
];

const _left = 12.0;

List<Thing> _week(Size size, Color ink) {
  const top = 27.0;
  final w = (size.width - _left - 10 - 4) / 2;
  final h = (size.height - top - 10 - 12) / 4;
  final names = [...weekdayNames, tr('Notes')];
  return [
    ..._title(tr('This week'), size, ink),
    for (final (index, name) in names.indexed) ...[
      _box(_left + (index % 2) * (w + 4), top + (index ~/ 2) * (h + 4), w, h, line: ink),
      ..._tag(
        name,
        _left + (index % 2) * (w + 4) + 2.5,
        top + (index ~/ 2) * (h + 4) + 2.5,
        24,
        index < 7 ? _tints[index] : const Color(0xFFEFE6DA),
      ),
    ],
  ];
}

List<Thing> _day(Size size, Color ink) {
  const rows = 15;
  const top = 36.0;
  final a = (size.width - _left - 15) * 0.46;
  final x = _left + a + 5;
  final b = size.width - 10 - x;
  final step = (size.height - 12 - top) / rows;
  final todo = ((size.height * 0.62 - 38) / 9).floor();
  final notes = size.height * 0.62 + 4;
  return [
    ..._title(tr('Today'), size, ink),
    ..._label(tr('Schedule'), _left, 26, a, _tints[1]),
    _rules([
      for (var i = 0; i <= rows; i++) (_left, top + i * step, _left + a, top + i * step),
    ], ink),
    for (var i = 0; i < rows; i++)
      _words('${i + 6}'.padLeft(2, '0'), _left + 1, top + (i + 0.5) * step, 3, ink),
    ..._tag(tr('To do'), x, 26, 32, _tints[0]),
    for (var i = 0; i < todo; i++) _box(x, 38 + i * 9, 4.5, 4.5, line: ink, r: 0.8),
    if (todo > 0)
      _rules([for (var i = 0; i < todo; i++) (x + 7, 42.8 + i * 9, x + b, 42.8 + i * 9)], ink),
    _box(x, notes, b, size.height - 12 - notes, line: ink),
    _words(tr('Notes'), x + 3, notes + 5, 3.6, ink),
  ];
}

List<Thing> _habits(Size size, Color ink) {
  const rows = 31;
  const left = 20.0;
  const top = 48.0;
  final width = size.width - left - 10;
  final columns = (width / 17).round().clamp(5, 9);
  final w = width / columns;
  final step = (size.height - 10 - top) / rows;
  return [
    _words(tr('Habits'), 14, 16, 12, ink, font: 'Caveat', bold: true),
    for (var i = 0; i < columns; i++)
      _box(left + i * w + 1, 26, w - 2, 20, fill: _tints[i % 7], r: 2),
    _rules(
      [
        for (var i = 0; i <= rows; i++) (left, top + i * step, left + width, top + i * step),
        for (var i = 0; i <= columns; i++) (left + i * w, top, left + i * w, top + rows * step),
      ],
      ink,
      0.5,
    ),
    for (var i = 0; i < rows; i++)
      _words('${i + 1}', left - 3.5, top + (i + 0.5) * step, 2.7, ink, centered: true),
  ];
}

List<Thing> _month(Size size, Color ink) {
  const top = 36.0;
  final width = size.width - _left - 10;
  final w = width / 7;
  final step = (size.height * 0.72 - top) / 6;
  final notes = size.height * 0.72 + 5;
  return [
    ..._title(tr('This month'), size, ink),
    for (var index = 0; index < 7; index++) ...[
      _box(_left + index * w + 0.6, 27, w - 1.2, 7, fill: _tints[index], r: 2),
      _words(shortWeekday(index), _left + (index + 0.5) * w, 30.5, 3.3, _onTint, centered: true),
    ],
    _rules([
      for (var i = 0; i <= 6; i++) (_left, top + i * step, _left + width, top + i * step),
      for (var i = 0; i <= 7; i++) (_left + i * w, top, _left + i * w, top + 6 * step),
    ], ink),
    _box(_left, notes, width, size.height - 10 - notes, line: ink),
    _words(tr('Notes'), _left + 3, notes + 5, 3.6, ink),
  ];
}

/// As large as [letters], or smaller where the word is longer than there's room for.
Words _within(
  String text,
  double x,
  double y,
  double room,
  double letters,
  Color color, {
  bool centered = false,
  bool bold = false,
  String font = 'PlusJakartaSans',
}) {
  final words = _words(text, x, y, letters, color, centered: centered, bold: bold, font: font);
  final wide = words.size.width;
  return wide <= room
      ? words
      : _words(
          text,
          x,
          y,
          letters * room / wide,
          color,
          centered: centered,
          bold: bold,
          font: font,
        );
}

/// As [_tag], as wide as its word asks for.
List<Thing> _label(String text, double x, double y, double room, Color tint) {
  final words = _within(text, 0, 0, room - 6, 3.6, _onTint);
  final w = math.min(room, math.max(20.0, words.size.width + 8));
  return [
    _box(x, y, w, 7, fill: tint, r: 3.5),
    _within(text, x + w / 2, y + 3.5, room - 6, 3.6, _onTint, centered: true),
  ];
}

Frame _form(FrameForm form, double x, double y, double size, {Color? line, Color? fill}) => Frame(
  id: freshId(),
  form: form,
  pose: Pose(Offset(x, y)),
  size: Size.square(size),
  line: line,
  filled: fill,
);

/// Things to tick off, in [columns]; how many depends on the height.
List<Thing> _ticks(
  Rect room,
  Color ink, {
  int columns = 1,
  double step = 9,
  FrameForm form = FrameForm.box,
}) {
  final rows = (room.height / step).floor();
  final w = (room.width - (columns - 1) * 6) / columns;
  final spots = [
    for (var column = 0; column < columns; column++)
      for (var row = 0; row < rows; row++)
        Offset(room.left + column * (w + 6), room.top + (row + 0.5) * step),
  ];
  return [
    for (final spot in spots)
      form == FrameForm.box
          ? _box(spot.dx, spot.dy - 2.25, 4.5, 4.5, line: ink, r: 0.8)
          : _form(form, spot.dx + 2.75, spot.dy, 5.5, line: ink),
    if (spots.isNotEmpty)
      _rules([
        for (final spot in spots) (spot.dx + 7.5, spot.dy + 2.4, spot.dx + w, spot.dy + 2.4),
      ], ink),
  ];
}

List<Thing> _recipe(Size size, Color ink) {
  final width = size.width - _left - 10;
  final photo = Size(width * 0.42, size.height * 0.24);
  final x = _left + photo.width + 6;
  final right = size.width - 10;
  final low = 28 + photo.height + 7;
  final a = width * 0.4;
  final steps = ((size.height - 12 - low - 10) / 17).floor();
  return [
    ..._title(tr('Recipe'), size, ink),
    _box(_left, 28, photo.width, photo.height, line: ink, fill: _tints[1].withValues(alpha: 0.45)),
    _within(
      tr('Photo'),
      _left + photo.width / 2,
      28 + photo.height / 2,
      photo.width - 6,
      3.6,
      ink,
      centered: true,
    ),
    for (final (index, (name, tint)) in [
      (tr('Time'), _tints[2]),
      (tr('Servings'), _tints[3]),
    ].indexed) ...[
      ..._label(name, x, 28 + index * photo.height / 2, right - x, tint),
      _rules([
        (x, 28 + (index + 0.86) * photo.height / 2, right, 28 + (index + 0.86) * photo.height / 2),
      ], ink),
    ],
    ..._label(tr('Ingredients'), _left, low, a, _tints[0]),
    ..._ticks(Rect.fromLTRB(_left, low + 10, _left + a, size.height - 10), ink, step: 8),
    ..._label(tr('Steps'), _left + a + 6, low, right - _left - a - 6, _tints[4]),
    for (var i = 0; i < steps; i++) ...[
      _form(FrameForm.circle, _left + a + 9, low + 14 + i * 17, 6, fill: _tints[6]),
      _words(
        '${i + 1}',
        _left + a + 9,
        low + 14 + i * 17,
        3.4,
        _onTint,
        centered: true,
        bold: true,
      ),
      _rules([
        (_left + a + 15, low + 17 + i * 17, right, low + 17 + i * 17),
        (_left + a + 15, low + 24.5 + i * 17, right, low + 24.5 + i * 17),
      ], ink),
    ],
  ];
}

List<Thing> _trip(Size size, Color ink) {
  final right = size.width - 10;
  final width = right - _left;
  final half = (width - 6) / 2;
  // As many days as there's room for, on a small page two.
  final last = size.height - (size.height > 190 ? 38 : 30);
  final photo = (last - 46) * 0.36;
  final low = 46 + photo + 5;
  final count = ((last - low) / 13).floor().clamp(1, 3);
  final h = (last - low) / count - 3;
  return [
    ..._title(tr('Our trip'), size, ink),
    for (final (index, name) in [tr('Where to'), tr('When')].indexed) ...[
      ..._label(name, _left + index * (half + 6), 27, half, _tints[index + 2]),
      _rules([(_left + index * (half + 6), 42, _left + index * (half + 6) + half, 42)], ink),
    ],
    for (var i = 0; i < 2; i++) ...[
      _box(
        _left + i * (half + 6),
        46,
        half,
        photo,
        line: ink,
        fill: _tints[3].withValues(alpha: 0.4),
      ),
      _within(
        tr('Photo'),
        _left + i * (half + 6) + half / 2,
        46 + photo / 2,
        half - 6,
        3.6,
        ink,
        centered: true,
      ),
    ],
    for (var i = 0; i < count; i++) ...[
      _box(_left, low + i * (h + 3), width, h, line: ink),
      ..._label(
        tr('Day {number}', {'number': i + 1}),
        _left + 2,
        low + i * (h + 3) + 2,
        half,
        _tints[i + 4],
      ),
    ],
    ..._label(tr('Don’t forget'), _left, last + 2, width, _tints[1]),
    ..._ticks(Rect.fromLTRB(_left, last + 11, right, size.height - 9), ink, columns: 2, step: 8),
  ];
}

List<Thing> _films(Size size, Color ink) {
  const top = 28.0;
  final right = size.width - 10;
  final rows = ((size.height - 10 - top) / 11).floor();
  final stars = right - 5 * 6.0;
  return [
    ..._title(tr('Films to watch'), size, ink),
    for (var i = 0; i < rows; i++) ...[
      _box(_left, top + i * 11 + 2.5, 6, 6, fill: _tints[i % 7], r: 1.4),
      for (var star = 0; star < 5; star++)
        _form(FrameForm.star, stars + star * 6 + 3, top + i * 11 + 5.5, 5, line: ink),
    ],
    _rules([
      for (var i = 0; i < rows; i++) (_left + 9, top + i * 11 + 9, stars - 3, top + i * 11 + 9),
    ], ink),
  ];
}

List<Thing> _books(Size size, Color ink) {
  const top = 28.0;
  final width = size.width - _left - 10;
  final columns = size.width > 130 ? 4 : 3;
  final w = (width - (columns - 1) * 6) / columns;
  final h = w * 1.35;
  final rows = math.max(1, ((size.height - 8 - top) / (h + 16)).floor());
  final step = (size.height - 8 - top) / rows;
  final spots = [
    for (var row = 0; row < rows; row++)
      for (var column = 0; column < columns; column++)
        Offset(_left + column * (w + 6), top + row * step),
  ];
  return [
    ..._title(tr('Books I read'), size, ink),
    for (final (index, spot) in spots.indexed) ...[
      _box(spot.dx, spot.dy, w, h, fill: _tints[index % 7], r: 1.2),
      for (var heart = 0; heart < 3; heart++)
        _form(
          FrameForm.heart,
          spot.dx + w / 2 + (heart - 1) * 6,
          spot.dy + h + 12.5,
          4.5,
          line: ink,
        ),
    ],
    _rules([
      for (final spot in spots) (spot.dx, spot.dy + h + 8, spot.dx + w, spot.dy + h + 8),
    ], ink),
  ];
}

List<Thing> _mood(Size size, Color ink) {
  const left = 20.0;
  const top = 36.0;
  final width = size.width - left - 10;
  final step = math.min((size.height - 28 - top) / 31, width / 12);
  final w = width / 12;
  final low = top + 31 * step + 5;
  final fifth = (size.width - _left - 10) / 5;
  return [
    ..._title(tr('My moods'), size, ink),
    for (var i = 0; i < 12; i++) ...[
      _box(left + i * w + 0.4, 27, w - 0.8, 7, fill: _tints[i % 7], r: 1.6),
      _within(
        monthLetter(i + 1),
        left + (i + 0.5) * w,
        30.5,
        w - 1.5,
        3.3,
        _onTint,
        centered: true,
      ),
    ],
    _rules(
      [
        for (var i = 0; i <= 31; i++) (left, top + i * step, left + width, top + i * step),
        for (var i = 0; i <= 12; i++) (left + i * w, top, left + i * w, top + 31 * step),
      ],
      ink,
      0.5,
    ),
    for (var i = 0; i < 31; i++)
      _words('${i + 1}', left - 3.5, top + (i + 0.5) * step, 2.5, ink, centered: true),
    for (final (index, tint) in const [
      Color(0xFFF2B544),
      Color(0xFF9CC48A),
      Color(0xFF8FBBD9),
      Color(0xFFB3A2DB),
      Color(0xFFE58C8C),
    ].indexed)
      _form(FrameForm.heart, _left + index * fifth + 3.5, low + 5, 7, fill: tint),
    _rules([
      for (var i = 0; i < 5; i++)
        (_left + i * fifth + 9, low + 8, _left + (i + 1) * fifth - 2, low + 8),
    ], ink),
  ];
}

List<Thing> _grateful(Size size, Color ink) {
  const top = 28.0;
  final right = size.width - 10;
  final h = (size.height - 10 - top) / 7;
  return [
    ..._title(tr('Grateful for'), size, ink),
    for (final (index, name) in weekdayNames.indexed) ...[
      _box(
        _left,
        top + index * h,
        right - _left,
        h - 3,
        fill: _tints[index].withValues(alpha: 0.5),
      ),
      _form(FrameForm.heart, _left + 6, top + index * h + 6, 6, fill: _tints[(index + 3) % 7]),
      _within(name, _left + 11, top + index * h + 6, right - _left - 16, 4, ink, bold: true),
      _rules([
        // On a small page beside the name, for want of room below it.
        if (h < 21)
          (size.width * 0.5, top + index * h + h - 6, right - 5, top + index * h + h - 6)
        else
          for (var y = 15.0; y < h - 5; y += 7)
            (_left + 5, top + index * h + y, right - 5, top + index * h + y),
      ], ink),
    ],
  ];
}

List<Thing> _shopping(Size size, Color ink) {
  final right = size.width - 10;
  final half = (right - _left - 6) / 2;
  final h = (size.height - 10 - 27 - 5) / 2;
  final kinds = [tr('Fruit and vegetables'), tr('Kitchen'), tr('House'), tr('Other')];
  return [
    ..._title(tr('Shopping list'), size, ink),
    for (final (index, kind) in kinds.indexed) ...[
      ..._label(
        kind,
        _left + (index % 2) * (half + 6),
        27 + (index ~/ 2) * (h + 5),
        half,
        _tints[const [2, 1, 3, 5][index]],
      ),
      ..._ticks(
        Rect.fromLTWH(_left + (index % 2) * (half + 6), 36 + (index ~/ 2) * (h + 5), half, h - 9),
        ink,
        step: 8.5,
      ),
    ],
  ];
}

List<Thing> _expenses(Size size, Color ink) {
  const top = 36.0;
  final right = size.width - 10;
  final width = right - _left;
  final low = size.height - 24;
  final rows = ((low - top) / 8.5).floor();
  final step = (low - top) / rows;
  final (a, b) = (_left + width * 0.2, _left + width * 0.7);
  return [
    ..._title(tr('Expenses'), size, ink),
    for (final (from, to, name, tint) in [
      (_left, a, tr('Date'), _tints[1]),
      (a, b, tr('What for'), _tints[3]),
      (b, right, tr('Amount'), _tints[2]),
    ]) ...[
      _box(from + 0.6, 27, to - from - 1.2, 7, fill: tint, r: 2),
      _within(name, (from + to) / 2, 30.5, to - from - 5, 3.6, _onTint, centered: true),
    ],
    _rules([
      for (var i = 0; i <= rows; i++) (_left, top + i * step, right, top + i * step),
      for (final x in [_left, a, b, right]) (x, top, x, low),
    ], ink),
    _box(b - width * 0.25, low + 4, width * 0.55, 11, line: ink, fill: _tints[6]),
    _within(tr('Total'), b - width * 0.25 + 3, low + 9.5, width * 0.22, 4, _onTint, bold: true),
  ];
}

List<Thing> _wishes(Size size, Color ink) => [
  ..._title(tr('Wish list'), size, ink),
  _box(_left, 27, size.width - _left - 10, 13, fill: _tints[4], r: 3),
  _within(
    tr('Colour a star for each one that came true.'),
    size.width / 2 + 1,
    33.5,
    size.width - _left - 18,
    4,
    _onTint,
    centered: true,
  ),
  ..._ticks(
    Rect.fromLTRB(_left, 45, size.width - 10, size.height - 9),
    ink,
    columns: size.width > 130 ? 2 : 1,
    step: 11,
    form: FrameForm.star,
  ),
];

List<Thing> _birthdays(Size size, Color ink) {
  const top = 27.0;
  final w = (size.width - _left - 10 - 6) / 3;
  final h = (size.height - top - 10 - 9) / 4;
  return [
    ..._title(tr('Birthdays'), size, ink),
    for (var i = 0; i < 12; i++) ...[
      _box(_left + (i % 3) * (w + 3), top + (i ~/ 3) * (h + 3), w, h, line: ink),
      _box(
        _left + (i % 3) * (w + 3) + 2,
        top + (i ~/ 3) * (h + 3) + 2,
        w - 4,
        6.5,
        fill: _tints[i % 7],
        r: 3.2,
      ),
      _within(
        monthNames[i],
        _left + (i % 3) * (w + 3) + w / 2,
        top + (i ~/ 3) * (h + 3) + 5.25,
        w - 9,
        3.6,
        _onTint,
        centered: true,
      ),
      _rules([
        for (var y = 16.0; y < h - 2; y += 7)
          (
            _left + (i % 3) * (w + 3) + 3,
            top + (i ~/ 3) * (h + 3) + y,
            _left + (i % 3) * (w + 3) + w - 3,
            top + (i ~/ 3) * (h + 3) + y,
          ),
      ], ink),
    ],
  ];
}

List<Thing> _meals(Size size, Color ink) {
  const top = 36.0;
  final right = size.width - 10;
  final days = (right - _left) * 0.16;
  final w = (right - _left - days) / 3;
  final low = size.height * 0.76;
  final h = (low - top) / 7;
  final meals = [tr('Breakfast'), tr('Lunch'), tr('Dinner')];
  return [
    ..._title(tr('Meals this week'), size, ink),
    for (final (index, meal) in meals.indexed) ...[
      _box(_left + days + index * w + 0.6, 27, w - 1.2, 7, fill: _tints[index + 1], r: 2),
      _within(meal, _left + days + (index + 0.5) * w, 30.5, w - 5, 3.6, _onTint, centered: true),
    ],
    for (var i = 0; i < 7; i++) ...[
      _box(_left, top + i * h + 0.6, days - 1.2, h - 1.2, fill: _tints[i], r: 2),
      _within(
        shortWeekday(i),
        _left + days / 2 - 0.6,
        top + (i + 0.5) * h,
        days - 4,
        3.6,
        _onTint,
        centered: true,
      ),
    ],
    _rules([
      for (var i = 0; i <= 7; i++) (_left + days, top + i * h, right, top + i * h),
      for (var i = 0; i <= 3; i++) (_left + days + i * w, top, _left + days + i * w, low),
    ], ink),
    ..._label(tr('To buy'), _left, low + 4, right - _left, _tints[5]),
    ..._ticks(Rect.fromLTRB(_left, low + 13, right, size.height - 8), ink, columns: 2, step: 8),
  ];
}
