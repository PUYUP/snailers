import 'dart:convert';

final _fromBytes = const Utf8Decoder().fuse(const JsonDecoder());

/// What stands in a file, straight from its bytes: nearly three times as fast as making a text
/// of it first.
Object? jsonOf(List<int> bytes) => _fromBytes.convert(bytes);

/// The same once more, that nobody else holds on to.
Object? copyOfJson(Object? json) => switch (json) {
  Map() => <String, Object?>{
    for (final MapEntry(:key, :value) in json.entries) '$key': copyOfJson(value),
  },
  List() => <Object?>[for (final one in json) copyOfJson(one)],
  _ => json,
};
