import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/kept/picture_files.dart';

/// The pictures of the collection on the phone, as files.
void main() {
  late Directory folder;
  setUp(() async => folder = await Directory.systemTemp.createTemp('pictures'));
  tearDown(() async {
    if (folder.existsSync()) await folder.delete(recursive: true);
  });

  Uint8List bytes(int length, [int of = 7]) => Uint8List(length)..fillRange(0, length, of);

  test('they’re there again after the app was closed', () async {
    var pictures = PictureFiles(folder);
    expect(await pictures.names(), isEmpty);
    expect(await pictures.read('a_thumb'), isNull);
    await pictures.put('a_thumb', bytes(3));
    await pictures.put('a', bytes(9, 1));
    expect(await pictures.read('a_thumb'), bytes(3));
    expect(pictures.size, 12);
    // Half of one, from when the phone gave up.
    File('${folder.path}/small/b_thumb.next').writeAsBytesSync([1]);
    pictures = PictureFiles(folder);
    expect(await pictures.names(), {'a_thumb', 'a'});
    expect(pictures.size, 12);
    expect(await pictures.read('a'), bytes(9, 1));
    // The same again is still one.
    await pictures.put('a', bytes(4));
    expect(pictures.size, 7);
  });

  test('what wasn’t looked at for the longest makes room, big and small by themselves', () async {
    final pictures = PictureFiles(folder, mostSmall: 100, mostBig: 50);
    for (var n = 0; n < 10; n++) {
      await pictures.put('0${n}_thumb', bytes(10));
    }
    expect(await pictures.names(), hasLength(10));
    expect(pictures.isFull, isTrue);
    // The first one was looked at since.
    final small = Directory('${folder.path}/small');
    for (final (n, file)
        in (small.listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path)))
            .indexed) {
      file.setLastModifiedSync(DateTime.now().subtract(Duration(days: 20 - n)));
    }
    final later = PictureFiles(folder, mostSmall: 100, mostBig: 50);
    expect(await later.read('00_thumb'), isNotNull);
    await later.put('big', bytes(45));
    expect(await later.names(), hasLength(11));
    await later.put('new_thumb', bytes(10));
    final left = await later.names();
    expect(left, containsAll(['00_thumb', 'new_thumb', 'big', '09_thumb']));
    expect(left, isNot(contains('01_thumb')));
    expect(left, isNot(contains('02_thumb')));
    expect(small.listSync(), hasLength(left.length - 1));
    expect(later.size, lessThanOrEqualTo(80 + 45));
  });

  test('one that the phone threw away itself isn’t there any more', () async {
    final pictures = PictureFiles(folder);
    await pictures.put('a_thumb', bytes(3));
    File('${folder.path}/small/a_thumb').deleteSync();
    expect(await pictures.read('a_thumb'), isNull);
    expect(await pictures.names(), isEmpty);
  });

  test('gone is gone, also what was still coming in', () async {
    final pictures = PictureFiles(folder);
    await pictures.put('a_thumb', bytes(3));
    await pictures.clear();
    await pictures.put('b_thumb', bytes(3));
    expect(folder.existsSync(), isFalse);
  });

  test('those seen elsewhere are here too, and cost none of one’s own', () async {
    final pictures = PictureFiles(folder, mostSmall: 100, mostSeen: 50);
    for (var n = 0; n < 5; n++) {
      await pictures.put('mine${n}_thumb', bytes(10));
    }
    for (var n = 0; n < 30; n++) {
      await pictures.put('feed${n}_thumb', bytes(10), elsewhere: true);
      await pictures.put('feed$n', bytes(12), elsewhere: true);
    }
    expect(await pictures.names(), {for (var n = 0; n < 5; n++) 'mine${n}_thumb'});
    expect(await pictures.read('feed29_thumb'), bytes(10));
    expect(await pictures.read('feed29'), bytes(12));
    expect(await pictures.read('feed0_thumb'), isNull);
    expect(pictures.size, lessThanOrEqualTo(50 + 50 + 50));

    final later = PictureFiles(folder, mostSmall: 100, mostSeen: 50);
    expect(await later.read('feed29_thumb'), bytes(10));
    expect(await later.names(), hasLength(5));
    expect(later.size, pictures.size);
    await later.clear();
    expect(folder.existsSync(), isFalse);
  });
}
