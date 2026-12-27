import 'dart:ui';

import 'canvas_words.dart';
import 'paint.dart' show wordsSize;
import 'shelf.dart' show freshId;
import 'things.dart';

/// A page laid out ahead of time, to be filled in later.
enum Skeleton {
  empty,
  week,
  day,
  habits,
  month;

  String get label => switch (this) {
    empty => say('Kosong', 'Empty'),
    week => say('Mingguan', 'Week'),
    day => say('Harian', 'Day'),
    habits => say('Kebiasaan', 'Habits'),
    month => say('Bulanan', 'Month'),
  };

  /// What's on a page of [size], in [ink]. All of it stays where it is while it's filled.
  List<Thing> build(Size size, Color ink) => [
    for (final thing in switch (this) {
      empty => const <Thing>[],
      week => _week(size, ink),
      day => _day(size, ink),
      habits => _habits(size, ink),
      month => _month(size, ink),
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

List<String> get _days => [
  say('Senin', 'Monday'),
  say('Selasa', 'Tuesday'),
  say('Rabu', 'Wednesday'),
  say('Kamis', 'Thursday'),
  say('Jumat', 'Friday'),
  say('Sabtu', 'Saturday'),
  say('Minggu', 'Sunday'),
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

List<Thing> _title(String text, Size size, Color ink) => [
  _words(text, 14, 16, 12, ink, font: 'Caveat', bold: true),
  _rules([(size.width - 54, 20, size.width - 10, 20)], ink),
];

List<Thing> _tag(String text, double x, double y, double w, Color tint) => [
  _box(x, y, w, 7, fill: tint, r: 3.5),
  _words(text, x + w / 2, y + 3.5, 3.6, _onTint, centered: true),
];

const _left = 12.0;

List<Thing> _week(Size size, Color ink) {
  const top = 27.0;
  final w = (size.width - _left - 10 - 4) / 2;
  final h = (size.height - top - 10 - 12) / 4;
  final names = [..._days, say('Catatan', 'Notes')];
  return [
    ..._title(say('Minggu ini', 'This week'), size, ink),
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
    ..._title(say('Hari ini', 'Today'), size, ink),
    ..._tag(say('Jadwal', 'Schedule'), _left, 26, 24, _tints[1]),
    _rules([
      for (var i = 0; i <= rows; i++) (_left, top + i * step, _left + a, top + i * step),
    ], ink),
    for (var i = 0; i < rows; i++)
      _words('${i + 6}'.padLeft(2, '0'), _left + 1, top + (i + 0.5) * step, 3, ink),
    ..._tag(say('Yang penting', 'To do'), x, 26, 32, _tints[0]),
    for (var i = 0; i < todo; i++) _box(x, 38 + i * 9, 4.5, 4.5, line: ink, r: 0.8),
    if (todo > 0)
      _rules([for (var i = 0; i < todo; i++) (x + 7, 42.8 + i * 9, x + b, 42.8 + i * 9)], ink),
    _box(x, notes, b, size.height - 12 - notes, line: ink),
    _words(say('Catatan', 'Notes'), x + 3, notes + 5, 3.6, ink),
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
    _words(say('Kebiasaan', 'Habits'), 14, 16, 12, ink, font: 'Caveat', bold: true),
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
    ..._title(say('Bulan ini', 'This month'), size, ink),
    for (final (index, name) in _days.indexed) ...[
      _box(_left + index * w + 0.6, 27, w - 1.2, 7, fill: _tints[index], r: 2),
      _words(name.substring(0, 3), _left + (index + 0.5) * w, 30.5, 3.3, _onTint, centered: true),
    ],
    _rules([
      for (var i = 0; i <= 6; i++) (_left, top + i * step, _left + width, top + i * step),
      for (var i = 0; i <= 7; i++) (_left + i * w, top, _left + i * w, top + 6 * step),
    ], ink),
    _box(_left, notes, width, size.height - 10 - notes, line: ink),
    _words(say('Catatan', 'Notes'), _left + 3, notes + 5, 3.6, ink),
  ];
}
