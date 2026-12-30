import 'dart:typed_data';

import 'outbox_files.dart' if (dart.library.js_interop) 'outbox_web.dart' as device;

/// How long a video is by now, whether it has its own sound, whether it's still recorded, and its
/// parts with the pauses between them ([VideoTake.parts]).
typedef MomentVideo = ({int ms, bool heard, bool going, List<int> parts});

/// A photo, note or video of a live session on its way to the server. Of a video only a still
/// goes there.
class PendingMoment {
  const PendingMoment({
    required this.id,
    required this.sessionId,
    required this.at,
    this.note,
    this.photoName,
    this.video,
    this.there = false,
    this.account,
    this.refused,
  });

  factory PendingMoment.fromJson(Map<String, Object?> json) => PendingMoment(
    id: json['id']! as String,
    sessionId: json['session_id']! as String,
    at: DateTime.parse(json['at']! as String),
    note: json['note'] as String?,
    photoName: json['photo_name'] as String?,
    video: switch (json['video_ms']) {
      final int ms => (
        ms: ms,
        heard: json['video_heard'] == true,
        going: json['video_going'] == true,
        parts: (json['video_parts'] as List<Object?>? ?? const []).cast<int>(),
      ),
      _ => null,
    },
    there: json['there'] == true,
    account: json['account'] as String?,
    refused: json['refused'] as String?,
  );

  /// Made here, so sending it twice never shows it twice.
  final String id;
  final String sessionId;
  final DateTime at;
  final String? note;

  /// Null for a note alone.
  final String? photoName;

  final MomentVideo? video;

  /// The server has it already, only not as long as it is by now.
  final bool there;

  /// Whose it is: it waits for them when they sign out. Null in what an older version kept.
  final String? account;

  /// Why the server doesn't take it.
  final String? refused;

  /// The server has it now.
  PendingMoment known() => but(there: true);

  PendingMoment but({String? account, String? Function()? refused, bool? there}) => PendingMoment(
    id: id,
    sessionId: sessionId,
    at: at,
    note: note,
    photoName: photoName,
    video: video,
    there: there ?? this.there,
    account: account ?? this.account,
    refused: refused == null ? this.refused : refused(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'session_id': sessionId,
    'at': at.toUtc().toIso8601String(),
    'note': note,
    'photo_name': photoName,
    if (video case final video?) ...{
      'video_ms': video.ms,
      'video_heard': video.heard,
      'video_going': video.going,
      'video_parts': video.parts,
    },
    if (there) 'there': true,
    'account': ?account,
    'refused': ?refused,
  };
}

/// Where moments wait until the server has them.
abstract interface class OutboxStore {
  /// Oldest first.
  Future<List<PendingMoment>> load();

  /// Without a [photo] the one that's kept with it already stays.
  Future<void> save(PendingMoment moment, Uint8List? photo);
  Future<Uint8List?> photo(PendingMoment moment);
  Future<void> remove(String id);
}

/// The phone's own files, so they outlive the app; a browser keeps them while it's open.
OutboxStore deviceOutboxStore() => device.outboxStore();

class MemoryOutboxStore implements OutboxStore {
  final _kept = <String, (PendingMoment, Uint8List?)>{};

  @override
  Future<List<PendingMoment>> load() async => [for (final (moment, _) in _kept.values) moment];

  @override
  Future<void> save(PendingMoment moment, Uint8List? photo) async =>
      _kept[moment.id] = (moment, photo ?? _kept[moment.id]?.$2);

  @override
  Future<Uint8List?> photo(PendingMoment moment) async => _kept[moment.id]?.$2;

  @override
  Future<void> remove(String id) async => _kept.remove(id);
}
