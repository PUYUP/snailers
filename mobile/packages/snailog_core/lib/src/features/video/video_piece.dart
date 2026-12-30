import '../live/application/span.dart';
import '../sound/sound_piece.dart';

/// One stretch of video without a gap. A pause begins a new one, and so do every
/// [VideoRecorder.pieceLasts]: each says by itself when it was, and what goes wrong with one never
/// costs the others.
class VideoPiece {
  const VideoPiece({
    required this.id,
    required this.about,
    required this.began,
    required this.ms,
    required this.heard,
    this.take = '',
    this.title = '',
    this.bytes = 0,
    this.cloud = CloudPlace.none,
    this.here = true,
  });

  factory VideoPiece.fromJson(Map<String, Object?> json) => VideoPiece(
    id: json['id']! as String,
    about: (kind: SoundKind.values.byName(json['kind']! as String), id: json['about']! as String),
    take: json['take'] as String? ?? '',
    title: json['title'] as String? ?? '',
    began: json['began']! as int,
    ms: json['ms']! as int,
    heard: json['heard'] as bool? ?? false,
    bytes: json['bytes'] as int? ?? 0,
    cloud: CloudPlace.values.asNameMap()[json['cloud']] ?? CloudPlace.none,
    here: json['away'] != true,
  );

  final String id;

  /// One time that somebody recorded, from its beginning until they ended it.
  final String take;

  /// What was being made.
  final SoundAbout about;
  final String title;

  /// By the clock, in milliseconds.
  final int began;
  final int ms;

  /// With the sound that was there.
  final bool heard;
  final int bytes;
  final CloudPlace cloud;

  /// It's on this phone. If not, it's in the cloud and this is what's known of it.
  final bool here;

  int get ended => began + ms;
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(began);

  VideoPiece but({String? title, int? ms, int? bytes, CloudPlace? cloud, bool? here}) => VideoPiece(
    id: id,
    about: about,
    take: take,
    title: title ?? this.title,
    began: began,
    ms: ms ?? this.ms,
    heard: heard,
    bytes: bytes ?? this.bytes,
    cloud: cloud ?? this.cloud,
    here: here ?? this.here,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': about.kind.name,
    'about': about.id,
    'take': take,
    'title': title,
    'began': began,
    'ms': ms,
    'heard': heard,
    'bytes': bytes,
    if (cloud != CloudPlace.none) 'cloud': cloud.name,
    if (!here) 'away': true,
  };
}

/// A video as people know it: all of one time that was recorded, with its pauses left out.
class VideoTake {
  VideoTake(this.pieces) : assert(pieces.isNotEmpty);

  /// [pieces], the oldest first, by the time they're from.
  static List<VideoTake> all(List<VideoPiece> pieces) {
    final takes = <String, List<VideoPiece>>{};
    for (final piece in pieces) {
      (takes[piece.take.isEmpty ? piece.id : piece.take] ??= []).add(piece);
    }
    return [for (final pieces in takes.values) VideoTake(pieces)];
  }

  /// The oldest first.
  final List<VideoPiece> pieces;

  String get id => pieces.first.take.isEmpty ? pieces.first.id : pieces.first.take;
  String get title => pieces.first.title;
  DateTime get at => pieces.first.at;
  int get ended => pieces.last.ended;
  int get ms => pieces.fold(0, (sum, piece) => sum + piece.ms);
  int get bytes => pieces.fold(0, (sum, piece) => sum + piece.bytes);

  /// When it was recorded and when it was paused: each part as when it begins, in milliseconds
  /// from the first on, and how long it is.
  List<int> get parts {
    final spans = spansOf([for (final piece in pieces) (began: piece.began, ended: piece.ended)]);
    return [
      for (final span in spans) ...[span.began - spans.first.began, span.ended! - span.began],
    ];
  }

  /// Some of it has sound.
  bool get heard => pieces.any((piece) => piece.heard);

  SoundAbout get about => pieces.first.about;

  /// All of it can be watched without a connection.
  bool get isHere => pieces.every((piece) => piece.here);

  /// All of it is there, or at least a part.
  bool get inCloud => pieces.every((piece) => piece.cloud == CloudPlace.kept);
  bool get partInCloud => pieces.any((piece) => piece.cloud == CloudPlace.kept);
  bool get goesToCloud => pieces.any((piece) => piece.cloud == CloudPlace.wanted);

  /// Which piece is played at [ms], and where in it.
  (VideoPiece, int) partAt(int ms) {
    var left = ms;
    for (final piece in pieces) {
      if (left < piece.ms) return (piece, left);
      left -= piece.ms;
    }
    return (pieces.last, pieces.last.ms);
  }
}
