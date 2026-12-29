import 'dart:typed_data';

import 'outbox_files.dart' if (dart.library.js_interop) 'outbox_web.dart' as device;

/// A photo or note of a live session on its way to the server.
class PendingMoment {
  const PendingMoment({
    required this.id,
    required this.sessionId,
    required this.at,
    this.note,
    this.photoName,
    this.account,
    this.refused,
  });

  factory PendingMoment.fromJson(Map<String, Object?> json) => PendingMoment(
    id: json['id']! as String,
    sessionId: json['session_id']! as String,
    at: DateTime.parse(json['at']! as String),
    note: json['note'] as String?,
    photoName: json['photo_name'] as String?,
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

  /// Whose it is: it waits for them when they sign out. Null in what an older version kept.
  final String? account;

  /// Why the server doesn't take it.
  final String? refused;

  PendingMoment but({String? account, String? Function()? refused}) => PendingMoment(
    id: id,
    sessionId: sessionId,
    at: at,
    note: note,
    photoName: photoName,
    account: account ?? this.account,
    refused: refused == null ? this.refused : refused(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'session_id': sessionId,
    'at': at.toUtc().toIso8601String(),
    'note': note,
    'photo_name': photoName,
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
