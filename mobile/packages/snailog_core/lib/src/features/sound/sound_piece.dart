import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// What a sound was recorded with.
enum SoundKind {
  /// A live session, by its id.
  live,

  /// A page of a digital journal, by its id on the shelf.
  page,

  /// For another phone of theirs, by what that one calls it (`two/room_log.dart`).
  passing,

  /// The same, but the other phone never came for it: it's this one's own now.
  left,
}

/// Whether a recording is in the cloud (`cloud/cloud.dart`).
enum CloudPlace {
  /// Nothing was said about it: it goes there when all of them do.
  none,

  /// They took it out: it only goes there again when they say so.
  never,

  /// It's to be brought there.
  wanted,
  kept,
}

typedef SoundAbout = ({SoundKind kind, String id});

SoundAbout aboutPage(String page) => (kind: SoundKind.page, id: page);
SoundAbout aboutLive(String session) => (kind: SoundKind.live, id: session);

/// One stretch of sound without a gap. A pause, a call or another page begins a new one, so
/// each says by itself when it was, and the picture beside it is always the one of then.
class SoundPiece {
  SoundPiece({
    required this.id,
    required this.about,
    required this.began,
    this.title = '',
    this.ms = 0,
    this.bytes = 0,
    Uint8List? levels,
    this.open = false,
    this.sent = false,
    this.cloud = CloudPlace.none,
    this.here = true,
    this.source,
    this.whole,
    this.offset = 0,
  }) : levels = levels ?? Uint8List(0);

  factory SoundPiece.fromJson(Map<String, Object?> json) => SoundPiece(
    id: json['id']! as String,
    about: (kind: SoundKind.values.byName(json['kind']! as String), id: json['about']! as String),
    title: json['title'] as String? ?? '',
    began: json['began']! as int,
    ms: json['ms'] as int? ?? 0,
    bytes: json['bytes'] as int? ?? 0,
    levels: base64Decode(json['levels'] as String? ?? ''),
    open: json['open'] == true,
    sent: json['sent'] == true,
    cloud: CloudPlace.values.asNameMap()[json['cloud']] ?? CloudPlace.none,
    here: json['away'] != true,
  );

  /// Made here; the server will know it by the same.
  final String id;
  final SoundAbout about;

  /// What it belongs to was called then.
  final String title;

  /// When it began, in milliseconds since 1970.
  final int began;
  final int ms;
  final int bytes;

  /// How loud it was, [levelsASecond] times a second, 0 to 255: the wave that's drawn of it.
  final Uint8List levels;

  /// It's being recorded; or was, when the phone gave up.
  final bool open;

  /// It was brought to where the other phone gets it.
  final bool sent;
  final CloudPlace cloud;

  /// Its sound is on this phone. If not, it's in the cloud and this is what's known of it.
  final bool here;

  /// Where it's to be heard from when that isn't this phone.
  final Uri? source;

  /// It's only a part of that one, from [offset] milliseconds on.
  final SoundPiece? whole;
  final int offset;

  static const levelsASecond = 2;

  /// It's the picture that's played, with its sound if it isn't [isSilent] (`video/film.dart`).
  bool get isFilm => false;
  bool get isSilent => false;

  int get ended => began + ms;
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(began);

  /// [ms] of it, from [from] on. It [began] by the clock when it did in here, unless what's
  /// behind one another here wasn't then.
  SoundPiece part(int from, int ms, {int? began}) => SoundPiece(
    id: '$id@$from',
    about: about,
    title: title,
    began: began ?? this.began + from,
    ms: ms,
    levels: levelsIn(levels, from, from + ms),
    whole: this,
    offset: from,
  );

  /// Of [levels], those from [begin] to [end] in milliseconds.
  static Uint8List levelsIn(Uint8List levels, int begin, int end) {
    int at(int ms) => math.min(levels.length, ms * levelsASecond ~/ 1000);
    return levels.sublist(at(begin), math.max(at(begin), at(end)));
  }

  SoundPiece but({
    SoundAbout? about,
    String? title,
    int? ms,
    int? bytes,
    Uint8List? levels,
    bool? open,
    bool? sent,
    CloudPlace? cloud,
    bool? here,
  }) => SoundPiece(
    id: id,
    about: about ?? this.about,
    began: began,
    title: title ?? this.title,
    ms: ms ?? this.ms,
    bytes: bytes ?? this.bytes,
    levels: levels ?? this.levels,
    open: open ?? this.open,
    sent: sent ?? this.sent,
    cloud: cloud ?? this.cloud,
    here: here ?? this.here,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': about.kind.name,
    'about': about.id,
    if (title.isNotEmpty) 'title': title,
    'began': began,
    'ms': ms,
    'bytes': bytes,
    if (levels.isNotEmpty) 'levels': base64Encode(levels),
    if (open) 'open': true,
    if (sent) 'sent': true,
    if (cloud != CloudPlace.none) 'cloud': cloud.name,
    if (!here) 'away': true,
  };
}

/// All that was recorded with one thing, the oldest first.
class SoundOf {
  SoundOf(this.about, Iterable<SoundPiece> pieces)
    : pieces = [...pieces]..sort((a, b) => a.began.compareTo(b.began));

  final SoundAbout about;
  final List<SoundPiece> pieces;

  String get title => pieces.last.title;
  int get ms => pieces.fold(0, (sum, piece) => sum + piece.ms);
  int get bytes => pieces.fold(0, (sum, piece) => sum + piece.bytes);
  DateTime get at => pieces.first.at;

  /// All of it can be heard without a connection.
  bool get isHere => pieces.every((piece) => piece.here);

  /// All of it is there, or at least a part.
  bool get inCloud => pieces.every((piece) => piece.cloud == CloudPlace.kept);
  bool get partInCloud => pieces.any((piece) => piece.cloud == CloudPlace.kept);
  bool get goesToCloud => pieces.any((piece) => piece.cloud == CloudPlace.wanted);

  /// Its wave in [bars] bars, 0 to 1 each.
  List<double> wave(int bars) => waveOf([for (final piece in pieces) piece.levels], bars);

  /// By what they belong to, the newest first.
  static List<SoundOf> all(Iterable<SoundPiece> pieces) {
    final groups = <SoundAbout, List<SoundPiece>>{};
    for (final piece in pieces) {
      if (!piece.open) (groups[piece.about] ??= []).add(piece);
    }
    return [for (final MapEntry(:key, :value) in groups.entries) SoundOf(key, value)]
      ..sort((a, b) => b.pieces.last.began.compareTo(a.pieces.last.began));
  }
}

/// [levels] one after the other, in [bars] bars from 0 to 1. The loudest moment in the time of a
/// bar is what's heard of it; a quiet evening still has a wave.
List<double> waveOf(List<Uint8List> levels, int bars) {
  final count = levels.fold(0, (sum, one) => sum + one.length);
  if (count == 0) return List.filled(bars, 0);
  final out = List.filled(bars, 0.0);
  var at = 0;
  var most = 0;
  for (final some in levels) {
    for (final level in some) {
      final bar = at++ * bars ~/ count;
      out[bar] = math.max(out[bar], level / 255);
      most = math.max(most, level);
    }
  }
  if (count < bars) {
    // Fewer levels than bars: each is as wide as it takes.
    final all = [for (final some in levels) ...some];
    for (var bar = 0; bar < bars; bar++) {
      out[bar] = all[bar * count ~/ bars] / 255;
    }
  }
  final louder = most == 0 ? 1.0 : math.min(3.0, 255 / most);
  return [for (final one in out) math.min(1, one * louder)];
}
