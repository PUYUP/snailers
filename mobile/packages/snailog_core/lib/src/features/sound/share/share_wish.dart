import 'dart:convert';
import 'dart:typed_data';

import '../sound_piece.dart';

/// Why it isn't heard by others yet, though it was sent.
enum ShareHold {
  /// There's nothing to be seen yet that it belongs to.
  notSeen,

  /// This month's creations are used up.
  usedUp,

  /// The full session has to be in the cloud first.
  uploading,

  /// The full session can only be shared with PRO + Recording.
  noPlan,

  /// It wasn't taken.
  refused,
}

/// Where a part is in the file that's shared, and when it was.
typedef SharePart = ({int at, int began, int ms});

/// What someone chose others to hear, or not to hear any more, and that the server has yet to
/// be told. The excerpts are cut already: they can be sent when the recording is gone.
class ShareWish {
  ShareWish({
    required this.id,
    required this.about,
    this.parts = const [],
    this.full = const [],
    Uint8List? levels,
    this.token,
    this.sentAt = 0,
    this.held,
  }) : levels = levels ?? Uint8List(0);

  factory ShareWish.fromJson(Map<String, Object?> json) => ShareWish(
    id: json['id']! as String,
    about: (kind: SoundKind.values.byName(json['kind']! as String), id: json['about']! as String),
    parts: [
      for (final part in (json['parts'] as List? ?? const []).cast<List<Object?>>())
        (at: part[0]! as int, began: part[1]! as int, ms: part[2]! as int),
    ],
    full: (json['full'] as List? ?? const []).cast<String>(),
    levels: base64Decode(json['levels'] as String? ?? ''),
    token: json['token'] as String?,
    sentAt: json['sent'] as int? ?? 0,
    held: ShareHold.values.asNameMap()[json['held']],
  );

  final String id;
  final SoundAbout about;

  /// None, and nothing in [full]: only its maker hears it again.
  final List<SharePart> parts;

  /// The recordings that are heard from beginning to end, by their ids.
  final List<String> full;
  final Uint8List levels;

  /// Its file was brought to the storage, then; the server knows it by this.
  final String? token;
  final int sentAt;
  final ShareHold? held;

  bool get takesBack => parts.isEmpty && full.isEmpty;

  ShareWish but({String? Function()? token, int? sentAt, ShareHold? Function()? held}) => ShareWish(
    id: id,
    about: about,
    parts: parts,
    full: full,
    levels: levels,
    token: token == null ? this.token : token(),
    sentAt: sentAt ?? this.sentAt,
    held: held == null ? this.held : held(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': about.kind.name,
    'about': about.id,
    'parts': [
      for (final part in parts) [part.at, part.began, part.ms],
    ],
    if (full.isNotEmpty) 'full': full,
    'levels': base64Encode(levels),
    'token': ?token,
    'sent': sentAt,
    'held': ?held?.name,
  };
}
