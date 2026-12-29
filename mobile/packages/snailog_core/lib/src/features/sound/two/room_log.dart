import '../sound_piece.dart';

/// From when until when the second phone's sound belongs to what: a page that was open, a live
/// session. There's none while it was paused.
class Stretch {
  Stretch(this.about, this.title, this.from, [this.to]);

  factory Stretch.fromJson(Map<String, Object?> json) => Stretch(
    (kind: SoundKind.values.byName(json['kind']! as String), id: json['about']! as String),
    json['title'] as String? ?? '',
    json['from']! as int,
    json['to'] as int?,
  );

  final SoundAbout about;
  final String title;
  final int from;

  /// Null as long as it lasts.
  int? to;

  Map<String, Object?> toJson() => {
    'kind': about.kind.name,
    'about': about.id,
    if (title.isNotEmpty) 'title': title,
    'from': from,
    'to': ?to,
  };
}

typedef Cut = ({Stretch of, int begin, int end});

/// What the main phone remembers of a recording made by another one. That one only listens, also
/// without a connection; which part of it belongs to which page is only known here.
class RoomLog {
  RoomLog({
    required this.id,
    List<Stretch>? stretches,
    this.ended,
    Set<String>? got,
    this.total,
    this.joined = false,
  }) : stretches = stretches ?? [],
       got = got ?? {};

  factory RoomLog.fromJson(Map<String, Object?> json) => RoomLog(
    id: json['id']! as String,
    stretches: [
      for (final one in json['stretches']! as List) Stretch.fromJson((one as Map).cast()),
    ],
    ended: json['ended'] as int?,
    got: {...(json['got'] as List? ?? const []).cast<String>()},
    total: json['total'] as int?,
    joined: json['joined'] == true,
  );

  final String id;
  final List<Stretch> stretches;

  /// When it was stopped.
  int? ended;

  /// The recordings that are here already, and how many there are in all once that's known.
  final Set<String> got;
  int? total;

  /// Another phone did come.
  bool joined;

  bool get isWhole => switch (total) {
    final total? => got.length >= total,
    null => false,
  };

  String get title => stretches.lastOrNull?.title ?? '';
  bool isOf(SoundAbout about) => stretches.any((one) => one.about == about);

  /// How long it was listened to with [about], in milliseconds.
  int msOf(SoundAbout about) => stretches
      .where((one) => one.about == about)
      .fold(0, (sum, one) => sum + (one.to ?? ended ?? one.from) - one.from);

  Stretch? get _open => switch (stretches.lastOrNull) {
    final last? when last.to == null => last,
    _ => null,
  };

  /// From [at] on it belongs to this.
  void begin(SoundAbout about, String title, int at) {
    if (_open?.about == about) return;
    pause(at);
    stretches.add(Stretch(about, title, at));
  }

  void pause(int at) => _open?.to = at;

  void end(int at) {
    pause(at);
    ended ??= at;
  }

  /// Less than this is a page someone only leafed past.
  static const _least = 400;

  /// Which parts of a recording that began at [began] and took [ms] belong to what, in
  /// milliseconds from its beginning. What was heard while it was paused here is left out: the
  /// other phone may not have heard of the pause until later. When it began by itself in such
  /// a pause, someone wanted that over there.
  List<Cut> cuts(int began, int ms) {
    final until = began + ms;
    final all = <Cut>[];
    for (final (i, one) in stretches.indexed) {
      final next = i + 1 < stretches.length ? stretches[i + 1].from : null;
      final to = one.to;
      final beganInPause = to != null && began > to && (next == null || began < next);
      final (from, end) = beganInPause ? (began, next ?? until) : (one.from, to ?? until);
      final (a, b) = (from > began ? from : began, end < until ? end : until);
      if (b - a >= _least) all.add((of: one, begin: a - began, end: b - began));
    }
    return all;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'stretches': [for (final one in stretches) one.toJson()],
    'ended': ?ended,
    if (got.isNotEmpty) 'got': [...got],
    'total': ?total,
    if (joined) 'joined': true,
  };
}

/// The id of the [n]th part of a recording: each time it's cut it comes out the same, so one that
/// was fetched twice is here once.
String partId(String id, int n) {
  if (n == 0) return id;
  final at = id.length - 4;
  final last = int.parse(id.substring(at), radix: 16) ^ n;
  return id.substring(0, at) + last.toRadixString(16).padLeft(4, '0');
}
