import 'dart:convert';
import 'dart:typed_data';

/// Writes a ZIP with its files as they are (photos don't get any smaller), one by one to
/// [_out] as they come: like `PicturePdf`, it never has to be in memory.
class StoredZip {
  StoredZip(this._out, {this.most = 0xFFFFFFFF});

  final void Function(Uint8List bytes) _out;

  /// Places from here on don't fit the old format; they're written down in the newer one.
  final int most;

  final List<({Uint8List name, int sum, int size, int at, int when})> _files = [];
  int _at = 0;

  static const _utf8 = 0x0800;
  static const _old = 20, _new = 45; // versions of the format

  void add(String path, Uint8List bytes, {DateTime? made}) {
    final file = (
      name: utf8.encode(path),
      sum: crc32(bytes),
      size: bytes.length,
      at: _at,
      when: _dosTime(made ?? DateTime.now()),
    );
    _files.add(file);
    _write(
      _Bytes()
        ..four(0x04034B50)
        ..two(_old)
        ..two(_utf8)
        ..two(0) // stored
        ..four(file.when)
        ..four(file.sum)
        ..four(file.size)
        ..four(file.size)
        ..two(file.name.length)
        ..two(0)
        ..all(file.name),
    );
    _add(bytes);
  }

  void finish() {
    final list = _at;
    for (final file in _files) {
      final far = file.at >= most;
      _write(
        _Bytes()
          ..four(0x02014B50)
          ..two(_new)
          ..two(far ? _new : _old)
          ..two(_utf8)
          ..two(0)
          ..four(file.when)
          ..four(file.sum)
          ..four(file.size)
          ..four(file.size)
          ..two(file.name.length)
          ..two(far ? 12 : 0)
          ..two(0) // no comment
          ..two(0)
          ..two(0)
          ..four(0)
          ..four(far ? 0xFFFFFFFF : file.at)
          ..all(file.name),
      );
      if (far) {
        _write(
          _Bytes()
            ..two(0x0001)
            ..two(8)
            ..eight(file.at),
        );
      }
    }
    final size = _at - list;
    final many = _files.length;
    final far = list >= most || many >= 0xFFFF;
    if (far) {
      final end = _at;
      _write(
        _Bytes()
          ..four(0x06064B50)
          ..eight(44)
          ..two(_new)
          ..two(_new)
          ..four(0)
          ..four(0)
          ..eight(many)
          ..eight(many)
          ..eight(size)
          ..eight(list)
          ..four(0x07064B50) // and where that is
          ..four(0)
          ..eight(end)
          ..four(1),
      );
    }
    _write(
      _Bytes()
        ..four(0x06054B50)
        ..four(0)
        ..two(far ? 0xFFFF : many)
        ..two(far ? 0xFFFF : many)
        ..four(far ? 0xFFFFFFFF : size)
        ..four(far ? 0xFFFFFFFF : list)
        ..two(0),
    );
  }

  void _write(_Bytes bytes) => _add(bytes.take());

  void _add(Uint8List bytes) {
    _at += bytes.length;
    _out(bytes);
  }

  /// To two seconds, as ZIP has it: the time in the lower half, the day in the upper.
  static int _dosTime(DateTime at) {
    final year = at.year.clamp(1980, 2107) - 1980;
    final day = year << 9 | at.month << 5 | at.day;
    return day << 16 | at.hour << 11 | at.minute << 5 | at.second >> 1;
  }
}

class _Bytes {
  final _bytes = BytesBuilder(copy: false);

  void two(int value) => _bytes.add([value & 0xFF, value >> 8 & 0xFF]);

  void four(int value) => this
    ..two(value & 0xFFFF)
    ..two(value >> 16 & 0xFFFF);

  void eight(int value) => this
    ..four(value & 0xFFFFFFFF)
    ..four(value ~/ 0x100000000);

  void all(List<int> bytes) => _bytes.add(bytes);

  Uint8List take() => _bytes.takeBytes();
}

final _sums = () {
  final table = Uint32List(256);
  for (var byte = 0; byte < 256; byte++) {
    var sum = byte;
    for (var bit = 0; bit < 8; bit++) {
      sum = sum.isOdd ? sum >> 1 ^ 0xEDB88320 : sum >> 1;
    }
    table[byte] = sum;
  }
  return table;
}();

int crc32(Uint8List bytes) {
  final table = _sums;
  var sum = 0xFFFFFFFF;
  for (var i = 0; i < bytes.length; i++) {
    sum = table[(sum ^ bytes[i]) & 0xFF] ^ sum >> 8;
  }
  return sum ^ 0xFFFFFFFF;
}
