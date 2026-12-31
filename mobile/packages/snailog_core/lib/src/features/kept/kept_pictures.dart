import 'dart:async';
import 'dart:ui' show Codec, ImmutableBuffer;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'kept_rules.dart' show Json, KeptRules;

/// The pictures this phone has, by the name that stands behind the `#` of an address. The
/// address is another one every few hours, the name stays.
abstract interface class KeptPictures {
  /// A small one, for the lists. The others are big ones that were looked at.
  static bool isSmall(String name) => name.endsWith('_thumb');

  /// Of a picture of one's own collection.
  static String? nameOf(String url) => _checked(_behind(url));

  /// Of one from elsewhere as well: the feed, a comment, a face. Those have a `+` in front.
  static String? anyNameOf(String url) {
    final name = _behind(url);
    return _checked(name.startsWith('+') ? name.substring(1) : name);
  }

  static String _behind(String url) {
    final at = url.indexOf('#');
    return at < 0 ? '' : url.substring(at + 1);
  }

  static String? _checked(String name) => _name.hasMatch(name) ? name : null;

  static final _name = RegExp(r'^[A-Za-z0-9_-]{1,120}$');

  /// Of one's own things.
  Future<Set<String>> names();

  Future<Uint8List?> read(String name);

  /// Those that weren't looked at for the longest make room when there are too many. Those
  /// from [elsewhere] only for each other: looking at the feed costs nobody a picture of their
  /// own.
  Future<void> put(String name, Uint8List bytes, {bool elsewhere = false});

  /// In bytes.
  int get size;

  /// The small ones have taken the room there is for them.
  bool get isFull;
}

/// How much of the collection is on this phone.
@immutable
class KeptStock {
  const KeptStock({
    this.kinds = const {},
    this.waiting = const {},
    this.pictures = 0,
    this.here = 0,
    this.bytes = 0,
    this.full = false,
  });

  /// How many things there are of each kind ([kindOf]).
  final Map<String, int> kinds;

  /// Of how many of those the server has yet to hear something.
  final Map<String, int> waiting;

  int get items => kinds.values.fold(0, (sum, count) => sum + count);

  /// Where it's found in the app: what's put away, wished for or used up isn't among the others.
  static String kindOf(Json item) => switch (item) {
    {'archived': true} => 'archived',
    {'kind': 'creation', 'published_at': null} => 'draft',
    {'status': final String status} when status != 'active' => status,
    _ => '${item['kind']}',
  };

  /// Small pictures there are, and how many of them are here.
  final int pictures;
  final int here;

  /// What all pictures here take, the big ones too.
  final int bytes;

  /// There's no room for more small ones.
  final bool full;

  @override
  bool operator ==(Object other) =>
      other is KeptStock &&
      mapEquals(other.kinds, kinds) &&
      mapEquals(other.waiting, waiting) &&
      other.pictures == pictures &&
      other.here == here &&
      other.bytes == bytes &&
      other.full == full;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(kinds.values),
    Object.hashAllUnordered(waiting.values),
    pictures,
    here,
    bytes,
    full,
  );
}

/// Of all small pictures of [items] the photos whose one isn't among [here], the covers first;
/// and how many things of each kind and pictures there are. Photos the server doesn't have yet are nowhere but here.
({List<String> missing, Map<String, int> kinds, int pictures}) missingPictures(
  Iterable<Json> items,
  Set<String> here,
) {
  final (covers, others) = (<String>[], <String>[]);
  final kinds = <String, int>{};
  var pictures = 0;
  for (final item in items) {
    kinds.update(KeptStock.kindOf(item), (count) => count + 1, ifAbsent: () => 1);
    for (final (index, photo) in ((item['photos'] as List?) ?? const []).cast<Json>().indexed) {
      final url = '${photo['thumbnail']}', name = KeptPictures.nameOf(url);
      if (name == null) continue;
      pictures++;
      if (url.startsWith(KeptRules.phone) || here.contains(name)) continue;
      (index == 0 ? covers : others).add('${photo['id']}');
    }
  }
  return (missing: [...covers, ...others], kinds: kinds, pictures: pictures);
}

/// What a picture is read with: its bytes, and whether it's the one that was asked for, or a
/// small one until that can be had.
typedef ReadPicture = Future<(Uint8List bytes, bool itself)> Function(String url);

/// A picture that needn't come from the net. The same one under every address it has.
@immutable
class KeptPicture extends ImageProvider<KeptPicture> {
  KeptPicture(this.url, this._read) : _name = KeptPictures.anyNameOf(url)!;

  final String url;
  final String _name;
  final ReadPicture _read;

  @visibleForTesting
  Future<(Uint8List, bool)> read() => _read(url);

  @override
  Future<KeptPicture> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(KeptPicture key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _load(key, decode),
        scale: 1,
        debugLabel: key.url,
        informationCollector: () => [DiagnosticsProperty<ImageProvider>('Picture', this)],
      );

  Future<Codec> _load(KeptPicture key, ImageDecoderCallback decode) async {
    try {
      final (bytes, itself) = await key._read(key.url);
      if (!itself) _forget(key);
      return await decode(await ImmutableBuffer.fromUint8List(bytes));
    } on Object {
      _forget(key);
      rethrow;
    }
  }

  /// Read anew the next time somebody wants to see it. Depending on where it failed it may not
  /// be in the cache yet.
  static void _forget(KeptPicture key) => scheduleMicrotask(() {
    PaintingBinding.instance.imageCache.evict(key);
  });

  @override
  bool operator ==(Object other) => other is KeptPicture && other._name == _name;

  @override
  int get hashCode => _name.hashCode;

  @override
  String toString() => 'KeptPicture($_name)';
}

/// As long as the app is open. For tests.
class MemoryPictures implements KeptPictures {
  final all = <String, Uint8List>{}, seen = <String, Uint8List>{};
  @override
  bool isFull = false;

  @override
  Future<Set<String>> names() async => all.keys.toSet();

  @override
  Future<Uint8List?> read(String name) async => all[name] ?? seen[name];

  @override
  Future<void> put(String name, Uint8List bytes, {bool elsewhere = false}) async =>
      (elsewhere ? seen : all)[name] = bytes;

  @override
  int get size => [...all.values, ...seen.values].fold(0, (sum, bytes) => sum + bytes.length);
}
