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
    this.title = '',
    this.bytes = 0,
  });

  factory VideoPiece.fromJson(Map<String, Object?> json) => VideoPiece(
    id: json['id']! as String,
    about: (kind: SoundKind.values.byName(json['kind']! as String), id: json['about']! as String),
    title: json['title'] as String? ?? '',
    began: json['began']! as int,
    ms: json['ms']! as int,
    heard: json['heard'] as bool? ?? false,
    bytes: json['bytes'] as int? ?? 0,
  );

  final String id;

  /// What was being made.
  final SoundAbout about;
  final String title;

  /// By the clock, in milliseconds.
  final int began;
  final int ms;

  /// With the sound that was there.
  final bool heard;
  final int bytes;

  int get ended => began + ms;
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(began);

  VideoPiece but({String? title, int? ms, int? bytes}) => VideoPiece(
    id: id,
    about: about,
    title: title ?? this.title,
    began: began,
    ms: ms ?? this.ms,
    heard: heard,
    bytes: bytes ?? this.bytes,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': about.kind.name,
    'about': about.id,
    'title': title,
    'began': began,
    'ms': ms,
    'heard': heard,
    'bytes': bytes,
  };
}
