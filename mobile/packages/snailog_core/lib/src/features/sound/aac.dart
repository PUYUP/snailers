import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

/// Sound as the phone's microphone gives it: AAC, in frames that each say how long they are
/// (ADTS). That can be written down as it comes, and whatever got written can be played: a
/// phone that dies in the middle of an evening only loses the last second.
///
/// To play it and to jump in it it's put in an m4a ([m4aOf]), which has a table of its frames.
/// Because a frame is never opened, a piece of the sound is made without losing anything.
class AacKind {
  const AacKind({required this.rate, this.channels = 1, this.profile = 2});

  /// Samples a second.
  final int rate;
  final int channels;

  /// 2 is AAC-LC.
  final int profile;

  /// In every frame of it.
  static const samples = 1024;

  static const _rates = [
    96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350, //
  ];

  /// How long so many frames are, in milliseconds.
  int lasting(int frames) => frames * samples * 1000 ~/ rate;

  /// The frame that's heard at [ms].
  int frameAt(int ms) => ms * rate ~/ (samples * 1000);

  /// What a player has to know before it hears the first frame.
  Uint8List get config {
    final index = math.max(0, _rates.indexOf(rate));
    final bits = profile << 11 | index << 7 | channels << 3;
    return Uint8List.fromList([bits >> 8 & 0xff, bits & 0xff]);
  }

  @override
  bool operator ==(Object other) =>
      other is AacKind &&
      other.rate == rate &&
      other.channels == channels &&
      other.profile == profile;

  @override
  int get hashCode => Object.hash(rate, channels, profile);
}

/// Where a frame is, without what's written before it.
typedef AacFrame = ({int start, int length});

/// Cuts what comes in into frames, however it's cut itself.
class AdtsCutter {
  AacKind? kind;

  Uint8List _rest = Uint8List(0);

  /// The whole frames, each still with its head, that are complete now; the rest waits.
  List<Uint8List> add(Uint8List bytes) {
    final all = _rest.isEmpty
        ? bytes
        : (BytesBuilder(copy: false)
                ..add(_rest)
                ..add(bytes))
              .takeBytes();
    final frames = <Uint8List>[];
    var at = 0;
    while (at + 7 <= all.length) {
      final length = _lengthAt(all, at);
      if (length == null) {
        at++; // not a head: look for the next one
        continue;
      }
      if (at + length > all.length) break;
      kind ??= _kindAt(all, at);
      frames.add(Uint8List.sublistView(all, at, at + length));
      at += length;
    }
    _rest = Uint8List.fromList(Uint8List.sublistView(all, at));
    return frames;
  }

  /// With its head; null when no frame begins there.
  static int? _lengthAt(Uint8List bytes, int at) {
    if (bytes[at] != 0xff || bytes[at + 1] & 0xf6 != 0xf0) return null;
    if (bytes[at + 2] >> 2 & 0xf >= AacKind._rates.length) return null;
    final length = (bytes[at + 3] & 3) << 11 | bytes[at + 4] << 3 | bytes[at + 5] >> 5;
    return length <= _headAt(bytes, at) ? null : length;
  }

  static int _headAt(Uint8List bytes, int at) => bytes[at + 1] & 1 == 1 ? 7 : 9;

  static AacKind _kindAt(Uint8List bytes, int at) => AacKind(
    rate: AacKind._rates[bytes[at + 2] >> 2 & 0xf],
    channels: (bytes[at + 2] & 1) << 2 | bytes[at + 3] >> 6,
    profile: (bytes[at + 2] >> 6) + 1,
  );
}

/// What's in a file as the microphone wrote it.
class AdtsFile {
  AdtsFile._(this.kind, this.frames);

  final AacKind kind;
  final List<AacFrame> frames;

  int get ms => kind.lasting(frames.length);

  /// Null when there's no sound in it. Half a frame at the end is left out.
  static AdtsFile? read(File file) {
    if (!file.existsSync()) return null;
    final (frames, head) = (<AacFrame>[], Uint8List(9));
    AacKind? kind;
    final open = file.openSync();
    try {
      final size = open.lengthSync();
      // A window at a time: a long evening doesn't have to fit in the memory.
      const window = 1 << 20;
      var (from, bytes) = (0, Uint8List(0));
      var at = 0;
      while (at + 7 <= size) {
        if (at < from || at + 9 > from + bytes.length) {
          open.setPositionSync(at);
          (from, bytes) = (at, open.readSync(window));
        }
        head.fillRange(0, 9, 0);
        final here = at - from;
        head.setRange(0, math.min(9, bytes.length - here), bytes, here);
        final length = AdtsCutter._lengthAt(head, 0);
        if (length == null) {
          at++;
          continue;
        }
        if (at + length > size) break;
        kind ??= AdtsCutter._kindAt(head, 0);
        final skip = AdtsCutter._headAt(head, 0);
        frames.add((start: at + skip, length: length - skip));
        at += length;
      }
    } finally {
      open.closeSync();
    }
    return kind == null || frames.isEmpty ? null : AdtsFile._(kind, frames);
  }
}

/// How long a sound is, and how much room it takes.
typedef SoundSize = ({int ms, int bytes});

/// Makes an m4a at [to] of what the microphone wrote in [from]. Null when there's no sound.
/// Beside what's on the screen.
Future<SoundSize?> m4aOf(File from, File to) {
  final (source, target) = (from.path, to.path);
  return Isolate.run(() {
    final sound = AdtsFile.read(File(source));
    if (sound == null) return null;
    final bytes = _writeM4a(File(source), File(target), sound.kind, sound.frames);
    return (ms: sound.ms, bytes: bytes);
  });
}

/// A part of the m4a in [from], from [begin] to [end] in milliseconds, as another one.
Future<SoundSize?> partOf(File from, File to, {required int begin, required int end}) {
  final (source, target) = (from.path, to.path);
  return Isolate.run(() {
    final sound = M4aFile.read(File(source));
    if (sound == null) return null;
    final first = sound.kind.frameAt(math.max(0, begin)).clamp(0, sound.frames.length);
    final last = sound.kind.frameAt(math.max(0, end)).clamp(first, sound.frames.length);
    if (last == first) return null;
    final frames = sound.frames.sublist(first, last);
    final bytes = _writeM4a(File(source), File(target), sound.kind, frames);
    return (ms: sound.kind.lasting(frames.length), bytes: bytes);
  });
}

/// Those of [from] behind one another, as one m4a: to keep somewhere else. They have to be alike,
/// as all that's recorded here is; one that isn't is left out.
Future<SoundSize?> joined(List<File> from, File to) {
  final (sources, target) = ([for (final file in from) file.path], to.path);
  return Isolate.run(() {
    AacKind? kind;
    final all = <(File, List<AacFrame>)>[];
    for (final path in sources) {
      final sound = M4aFile.read(File(path));
      if (sound == null || (kind ??= sound.kind) != sound.kind) continue;
      all.add((File(path), sound.frames));
    }
    if (kind == null) return null;
    final bytes = _writeAll(all, File(target), kind);
    return (ms: kind.lasting(all.fold(0, (sum, one) => sum + one.$2.length)), bytes: bytes);
  });
}

int _writeM4a(File from, File to, AacKind kind, List<AacFrame> frames) =>
    _writeAll([(from, frames)], to, kind);

/// Under another name until it's whole.
int _writeAll(List<(File, List<AacFrame>)> parts, File to, AacKind kind) {
  final fresh = File('${to.path}.new');
  final target = fresh.openSync(mode: FileMode.write);
  var written = 0;
  try {
    final head = m4aHead(kind, [
      for (final (_, frames) in parts)
        for (final frame in frames) frame.length,
    ]);
    target.writeFromSync(head);
    written = head.length;
    for (final (from, frames) in parts) {
      written += _copy(from, target, frames);
    }
    target.flushSync();
  } finally {
    target.closeSync();
  }
  fresh.renameSync(to.path);
  return written;
}

int _copy(File from, RandomAccessFile target, List<AacFrame> frames) {
  final source = from.openSync();
  final out = BytesBuilder(copy: false);
  var written = 0;
  try {
    var index = 0;
    while (index < frames.length) {
      // Frames that lie behind one another but for their heads are read in one go.
      final first = frames[index].start;
      var last = index;
      while (last + 1 < frames.length &&
          frames[last + 1].start + frames[last + 1].length - first < 1 << 20) {
        last++;
      }
      source.setPositionSync(first);
      final bytes = source.readSync(frames[last].start + frames[last].length - first);
      for (; index <= last; index++) {
        final (:start, :length) = frames[index];
        out.add(Uint8List.sublistView(bytes, start - first, start - first + length));
      }
      written += out.length;
      target.writeFromSync(out.takeBytes());
    }
  } finally {
    source.closeSync();
  }
  return written;
}

/// Everything of an m4a before the sound itself, for frames of these [sizes]. It's at the
/// front, so what's on a server begins to play before it's all here.
Uint8List m4aHead(AacKind kind, List<int> sizes) {
  const together = 32; // frames in a chunk: about a second
  final all = sizes.fold(0, (sum, size) => sum + size);
  final samples = sizes.length * AacKind.samples;
  final chunks = (sizes.length + together - 1) ~/ together;

  Uint8List moov(int first) {
    final offsets = <int>[];
    var at = first;
    for (var i = 0; i < sizes.length; i++) {
      if (i % together == 0) offsets.add(at);
      at += sizes[i];
    }
    const matrix = [0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000];
    final last = sizes.length % together;
    return _box('moov', [
      _box('mvhd', [
        _ints([0, 0, 0, kind.rate, samples, 0x10000]),
        [1, 0, 0, 0, 0, 0, 0, 0, 0, 0], // loudness, and room that's kept
        _ints(matrix),
        _ints([0, 0, 0, 0, 0, 0, 2]),
      ]),
      _box('trak', [
        _box('tkhd', [
          _ints([7, 0, 0, 1, 0, samples, 0, 0, 0, 0x1000000, ...matrix, 0, 0]),
        ]),
        _box('mdia', [
          _box('mdhd', [
            _ints([0, 0, 0, kind.rate, samples, 0x55c40000]),
          ]),
          _box('hdlr', [
            _ints([0, 0]),
            'soun'.codeUnits,
            _ints([0, 0, 0]),
            [0],
          ]),
          _box('minf', [
            _box('smhd', [
              _ints([0, 0]),
            ]),
            _box('dinf', [
              _box('dref', [
                _ints([0, 1]),
                _box('url ', [
                  _ints([1]),
                ]),
              ]),
            ]),
            _box('stbl', [
              _box('stsd', [
                _ints([0, 1]),
                _box('mp4a', [
                  _ints([0, 1, 0, 0]),
                  [0, kind.channels, 0, 16, 0, 0, 0, 0],
                  _ints([kind.rate << 16 & 0xffffffff]),
                  _esds(kind, sizes),
                ]),
              ]),
              _box('stts', [
                _ints([0, 1, sizes.length, AacKind.samples]),
              ]),
              _box('stsc', [
                if (last == 0 || chunks == 1)
                  _ints([0, 1, 1, chunks == 1 ? sizes.length : together, 1])
                else
                  _ints([0, 2, 1, together, 1, chunks, last, 1]),
              ]),
              _box('stsz', [
                _ints([0, 0, sizes.length, ...sizes]),
              ]),
              _box('stco', [
                _ints([0, offsets.length, ...offsets]),
              ]),
            ]),
          ]),
        ]),
      ]),
    ]);
  }

  final kindOfFile = _box('ftyp', [
    'M4A '.codeUnits,
    _ints([0]),
    'M4A mp42isom'.codeUnits,
  ]);
  final size = kindOfFile.length + moov(0).length + 8;
  return (BytesBuilder(copy: false)
        ..add(kindOfFile)
        ..add(moov(size))
        ..add(_ints([all + 8]))
        ..add('mdat'.codeUnits))
      .takeBytes();
}

Uint8List _esds(AacKind kind, List<int> sizes) {
  final config = kind.config;
  final all = sizes.fold(0, (sum, size) => sum + size);
  final seconds = math.max(1, sizes.length * AacKind.samples / kind.rate);
  final rate = (all * 8 / seconds).round();
  return _box('esds', [
    _ints([0]),
    [3, 23 + config.length, 0, 0, 0],
    [4, 15 + config.length, 0x40, 0x15, 0, 0x18, 0],
    _ints([rate, rate]),
    [5, config.length, ...config],
    [6, 1, 2],
  ]);
}

Uint8List _ints(List<int> values) {
  final bytes = ByteData(values.length * 4);
  for (final (index, value) in values.indexed) {
    bytes.setUint32(index * 4, value);
  }
  return bytes.buffer.asUint8List();
}

Uint8List _box(String name, List<List<int>> parts) {
  final inside = parts.fold(0, (sum, part) => sum + part.length);
  final out = BytesBuilder(copy: false)
    ..add(_ints([inside + 8]))
    ..add(name.codeUnits);
  parts.forEach(out.add);
  return out.takeBytes();
}

/// The frames of an m4a, of ours or of any phone.
class M4aFile {
  M4aFile._(this.kind, this.frames);

  final AacKind kind;
  final List<AacFrame> frames;

  int get ms => kind.lasting(frames.length);

  static M4aFile? read(File file) {
    if (!file.existsSync()) return null;
    final open = file.openSync();
    try {
      final size = open.lengthSync();
      var at = 0;
      while (at + 8 <= size) {
        open.setPositionSync(at);
        final head = ByteData.sublistView(open.readSync(16));
        if (head.lengthInBytes < 8) return null;
        var length = head.getUint32(0);
        if (length == 1 && head.lengthInBytes == 16) length = head.getUint64(8);
        if (length < 8) return null;
        if (head.getUint32(4) == _name('moov')) {
          open.setPositionSync(at);
          return _of(open.readSync(length));
        }
        at += length;
      }
      return null;
    } on RangeError {
      return null;
    } finally {
      open.closeSync();
    }
  }

  static int _name(String name) =>
      ByteData.sublistView(Uint8List.fromList(name.codeUnits)).getUint32(0);

  static M4aFile? _of(Uint8List moov) {
    final data = ByteData.sublistView(moov);
    // The content of the box at the end of [path].
    (int, int)? find(List<String> path) {
      var (from, to) = (8, moov.length);
      for (final name in path) {
        var found = false;
        while (from + 8 <= to) {
          final length = data.getUint32(from);
          if (length < 8) return null;
          if (data.getUint32(from + 4) == _name(name)) {
            (from, to) = (from + 8, from + length);
            found = true;
            break;
          }
          from += length;
        }
        if (!found) return null;
      }
      return (from, to);
    }

    const table = ['trak', 'mdia', 'minf', 'stbl'];
    final (sizes, chunks) = (find([...table, 'stsz']), find([...table, 'stco']));
    final (runs, about) = (find([...table, 'stsc']), find([...table, 'stsd']));
    final time = find(['trak', 'mdia', 'mdhd']);
    if (sizes == null || chunks == null || runs == null || about == null || time == null) {
      return null;
    }
    final count = data.getUint32(sizes.$1 + 8);
    final alike = data.getUint32(sizes.$1 + 4);
    final frames = <AacFrame>[];
    final (many, groups) = (data.getUint32(chunks.$1 + 4), data.getUint32(runs.$1 + 4));
    var group = 0;
    for (var chunk = 1; chunk <= many && frames.length < count; chunk++) {
      while (group + 1 < groups && data.getUint32(runs.$1 + 8 + (group + 1) * 12) <= chunk) {
        group++;
      }
      var start = data.getUint32(chunks.$1 + 8 + (chunk - 1) * 4);
      final inside = data.getUint32(runs.$1 + 8 + group * 12 + 4);
      for (var i = 0; i < inside && frames.length < count; i++) {
        final length = alike != 0 ? alike : data.getUint32(sizes.$1 + 12 + frames.length * 4);
        frames.add((start: start, length: length));
        start += length;
      }
    }
    final channels = data.getUint16(about.$1 + 8 + 8 + 8 + 8);
    return frames.isEmpty
        ? null
        : M4aFile._(AacKind(rate: data.getUint32(time.$1 + 12), channels: channels), frames);
  }
}
