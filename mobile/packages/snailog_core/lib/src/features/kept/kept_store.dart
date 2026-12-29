import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;

import '../../i18n/tr.dart';
import 'errand.dart';
import 'kept_pictures.dart';
import 'kept_rules.dart' show Json;
import 'kept_files.dart' if (dart.library.js_interop) 'kept_web.dart' as device;

/// There's no room on the phone to write down what was done.
class NotKept implements Exception {
  const NotKept();

  @override
  String toString() => tr('This couldn’t be saved. Is your phone full?');
}

/// How far the copy of the collection has come.
class KeptMark {
  const KeptMark({required this.after, this.ahead = Duration.zero, this.pictures = false});

  factory KeptMark.fromJson(Json json) => KeptMark(
    after: json['after']! as String,
    ahead: Duration(seconds: json['ahead'] as int? ?? 0),
    pictures: json['pictures'] as bool? ?? false,
  );

  /// What to ask the server for next.
  final String after;

  /// How much later it is on the server than by this phone's clock.
  final Duration ahead;

  /// The small pictures are all here too.
  final bool pictures;

  KeptMark withPictures({bool all = true}) => KeptMark(after: after, ahead: ahead, pictures: all);

  Json toJson() => {'after': after, 'ahead': ahead.inSeconds, 'pictures': pictures};
}

/// Something that was done without a connection, and that the server has yet to hear.
class KeptAct {
  const KeptAct({
    required this.number,
    required this.id,
    required this.at,
    required this.method,
    required this.path,
    required this.body,
    this.items = const {},
    this.event,
    this.errand,
    this.photos = const [],
    this.sent = false,
    this.tries = 0,
    this.refused,
  });

  factory KeptAct.fromJson(Json json) => KeptAct(
    number: json['number']! as int,
    id: json['id']! as String,
    at: DateTime.parse(json['at']! as String),
    method: json['method']! as String,
    path: json['path']! as String,
    body: (json['body'] as Map?)?.cast<String, Object?>() ?? const {},
    items: (json['items'] as Map?)?.cast<String, String>() ?? const {},
    event: json['event'] as Json?,
    errand: Errand.fromJson(json['errand']),
    photos: [
      for (final ratio in (json['photos'] as List?) ?? [?json['aspect_ratio']])
        (ratio as num).toDouble(),
    ],
    sent: json['sent'] as bool? ?? false,
    tries: json['tries'] as int? ?? 0,
    refused: json['refused'] as String?,
  );

  /// Its place among the others: they're told in the order they were done in.
  final int number;

  /// What it's called when it's sent, so it's only done once.
  final String id;
  final DateTime at;
  final String method;
  final String path;
  final Json body;

  /// What it changes, and what each of those was called then.
  final Map<String, String> items;

  /// How it's written in the history: that tells what it was, in words.
  final Json? event;

  /// What it was, if the history of the collection doesn't tell.
  final Errand? errand;

  /// How wide each of its photos is for its height. They wait beside it.
  final List<double> photos;

  /// The server has heard it. It's here until the copy says so too.
  final bool sent;

  /// How often the server fell over it.
  final int tries;

  /// Why the server doesn't take it.
  final String? refused;

  bool get waiting => !sent && refused == null;

  /// It's done to the copy, and the server is told of that. Anything else has nothing to do
  /// with the copy.
  bool get isOfCollection => path.startsWith('/api/v1/collection/');

  KeptAct but({
    Json? body,
    Map<String, String>? items,
    Json? event,
    Errand? errand,
    bool? sent,
    int? tries,
    String? Function()? refused,
  }) => KeptAct(
    number: number,
    id: id,
    at: at,
    method: method,
    path: path,
    body: body ?? this.body,
    items: items ?? this.items,
    event: event ?? this.event,
    errand: errand ?? this.errand,
    photos: photos,
    sent: sent ?? this.sent,
    tries: tries ?? this.tries,
    refused: refused == null ? this.refused : refused(),
  );

  Json toJson() => {
    'number': number,
    'id': id,
    'at': at.toUtc().toIso8601String(),
    'method': method,
    'path': path,
    'body': body,
    'items': items,
    'event': ?event,
    'errand': ?errand?.toJson(),
    if (photos.isNotEmpty) 'photos': photos,
    if (sent) 'sent': true,
    if (tries > 0) 'tries': tries,
    'refused': ?refused,
  };
}

/// A photo and its small picture.
typedef PhotoBytes = (Uint8List photo, Uint8List thumbnail);

/// Rows of the copy, each under its id.
typedef KeptRows = ({Map<String, Json> items, Map<String, Json> usages});

/// Part of a copy, as the server gives it.
class KeptPart {
  const KeptPart(this.items, this.usages, this.events);

  factory KeptPart.fromJson(Json json) {
    List<Json> rows(String name) => ((json[name] as List?) ?? const []).cast<Json>();
    return KeptPart(rows('items'), rows('usages'), rows('events'));
  }

  final List<Json> items, usages, events;

  bool get isEmpty => items.isEmpty && usages.isEmpty && events.isEmpty;
}

/// Where the phone keeps the collection of one account, and what was done with it that the
/// server doesn't know yet.
abstract interface class KeptStore {
  /// Of the copy; null until there's a whole one.
  Future<KeptMark?> mark();

  /// Of the new one that is still on its way.
  Future<KeptMark?> coming();

  /// More of the copy, or of the one that's [coming]. Rows take the place of those with the
  /// same id.
  Future<void> add(KeptPart part, KeptMark mark, {bool coming = false});

  /// The one that was coming is whole, and takes the place of the one before.
  Future<void> arrived();

  /// The copy can't go on from where it is: a new one is needed, from the beginning.
  Future<void> renew();

  Future<KeptRows> rows();

  /// All that happened to this item, as far as the server knows.
  Future<List<Json>> happened(String item);

  /// In the order they were done in.
  Future<List<KeptAct>> acts();

  /// Kept when this is done, whatever becomes of the app after it. [photos]: of a new one.
  Future<void> keep(KeptAct act, {List<PhotoBytes> photos = const []});

  Future<PhotoBytes?> photo(KeptAct act, [int at = 0]);

  Future<void> forget(KeptAct act);

  KeptPictures get pictures;

  /// The photos whose small picture isn't here, the covers first; and how many things and
  /// pictures there are.
  Future<({List<String> missing, Map<String, int> kinds, int pictures})> missing();

  /// Something to remember of this account, under a [name] of letters.
  Future<Json?> note(String name);

  Future<void> writeNote(String name, Json note);

  /// Everything of this account.
  Future<void> clear();
}

/// Opens the one of an account. Null where nothing can be kept, as in a browser.
typedef OpenKept = Future<KeptStore?> Function(String account);

OpenKept? get deviceKept => kIsWeb ? null : device.openKept;

/// As long as the app is open. For tests.
class MemoryKept implements KeptStore {
  KeptMark? _mark, _coming;
  final _rows = <String, Map<String, Json>>{'items': {}, 'usages': {}, 'events': {}};
  final _new = <String, Map<String, Json>>{'items': {}, 'usages': {}, 'events': {}};
  final kept = <int, KeptAct>{};
  final photos = <int, List<PhotoBytes>>{};

  @override
  final MemoryPictures pictures = MemoryPictures();

  @override
  Future<({List<String> missing, Map<String, int> kinds, int pictures})> missing() async =>
      missingPictures(_rows['items']!.values, await pictures.names());

  @override
  Future<KeptMark?> mark() async => _mark;

  @override
  Future<KeptMark?> coming() async => _coming;

  @override
  Future<void> add(KeptPart part, KeptMark mark, {bool coming = false}) async {
    final into = coming ? _new : _rows;
    for (final (name, rows) in [
      ('items', part.items),
      ('usages', part.usages),
      ('events', part.events),
    ]) {
      for (final row in rows) {
        into[name]!['${row['id']}'] = row;
      }
    }
    coming ? _coming = mark : _mark = mark;
  }

  @override
  Future<void> arrived() async {
    for (final name in _rows.keys.toList()) {
      _rows[name] = _new[name]!;
      _new[name] = {};
    }
    _mark = _coming;
    _coming = null;
  }

  @override
  Future<void> renew() async => _mark = _coming = null;

  @override
  Future<KeptRows> rows() async => (items: {..._rows['items']!}, usages: {..._rows['usages']!});

  @override
  Future<List<Json>> happened(String item) async => [
    for (final event in _rows['events']!.values)
      if (event['item'] == item) event,
  ];

  @override
  Future<List<KeptAct>> acts() async =>
      kept.values.toList()..sort((a, b) => a.number.compareTo(b.number));

  @override
  Future<void> keep(KeptAct act, {List<PhotoBytes> photos = const []}) async {
    kept[act.number] = act;
    if (photos.isNotEmpty) this.photos[act.number] = photos;
  }

  @override
  Future<PhotoBytes?> photo(KeptAct act, [int at = 0]) async =>
      photos[act.number]?.elementAtOrNull(at);

  @override
  Future<void> forget(KeptAct act) async {
    kept.remove(act.number);
    photos.remove(act.number);
  }

  final _notes = <String, Json>{};

  @override
  Future<Json?> note(String name) async => _notes[name];

  @override
  Future<void> writeNote(String name, Json note) async => _notes[name] = note;

  @override
  Future<void> clear() async {
    _mark = _coming = null;
    _notes.clear();
    for (final rows in [..._rows.values, ..._new.values]) {
      rows.clear();
    }
    kept.clear();
    photos.clear();
    pictures.all.clear();
  }
}
