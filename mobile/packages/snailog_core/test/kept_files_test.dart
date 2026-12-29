import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/kept/kept_files.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart';
import 'package:snailog_core/src/features/kept/kept_store.dart';

import 'support/fake_collection.dart';

/// What the phone keeps of a collection, in files. A phone gives up when it likes: in the middle
/// of a line, or between two files.
void main() {
  late Directory folder;
  late KeptFiles files;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('kept');
    files = await KeptFiles.open(folder);
  });
  tearDown(() => folder.delete(recursive: true));

  Json item(int n, {String? name}) => detailJson(itemJson(id: 'item-$n', name: name ?? 'Item $n'));
  Json event(int n, String item) => {
    'id': 'event-$n',
    'item': item,
    'type': 'updated',
    'payload': <String, Object?>{},
    'occurred_at': '2026-12-29T10:00:00Z',
    'recorded_at': '2026-12-29T10:00:00Z',
  };
  const mark = KeptMark(after: 'since.1.a', ahead: Duration(minutes: 3), pictures: true);
  File file(String name) => File('${folder.path}/$name');

  Future<List<String>> names([KeptFiles? from]) async => [
    for (final row in (await (from ?? files).rows()).items.values) '${row['name']}',
  ];

  test('a new copy counts once it is whole', () async {
    expect(await files.mark(), isNull);
    await files.add(KeptPart([item(1)], [], []), const KeptMark(after: 'items.2'), coming: true);
    expect(await files.mark(), isNull);
    expect(await names(), isEmpty);
    // The app is closed in between: it goes on where it was.
    files = await KeptFiles.open(folder);
    expect((await files.coming())!.after, 'items.2');
    await files.add(
      KeptPart(
        [item(2)],
        [
          {'id': 'u1'},
        ],
        [event(1, 'item-1')],
      ),
      mark,
      coming: true,
    );
    await files.arrived();
    for (final these in [files, await KeptFiles.open(folder)]) {
      final now = (await these.mark())!;
      expect((now.after, now.ahead, now.pictures), ('since.1.a', const Duration(minutes: 3), true));
      expect(await these.coming(), isNull);
      expect(await names(these), ['Item 1', 'Item 2']);
      expect((await these.rows()).usages.keys, ['u1']);
      expect(await these.happened('item-1'), hasLength(1));
      expect(await these.happened('item-2'), isEmpty);
    }
  });

  Future<void> aCopy() async {
    await files.add(KeptPart([item(1), item(2)], [], [event(1, 'item-1')]), mark, coming: true);
    await files.arrived();
  }

  test('what comes later takes the place of what was there', () async {
    await aCopy();
    await files.add(
      KeptPart([item(2, name: 'Another'), item(3)], [], [event(1, 'item-1'), event(2, 'item-1')]),
      const KeptMark(after: 'since.2.b'),
    );
    expect(await names(), ['Item 1', 'Another', 'Item 3']);
    // The last few minutes come again each time: once is enough.
    await files.add(KeptPart([], [], [event(2, 'item-1')]), const KeptMark(after: 'since.2.b'));
    expect(await files.happened('item-1'), hasLength(2));
    expect(file('events.log').readAsLinesSync().length, lessThan(5));
    expect((await (await KeptFiles.open(folder)).mark())!.after, 'since.2.b');
  });

  test('half a line does no harm, to itself or to what comes after it', () async {
    await aCopy();
    for (final name in ['items', 'events']) {
      file('$name.log').writeAsStringSync('{"id": "item-1", "name": "Ha', mode: FileMode.append);
    }
    // Half of a letter, even.
    file('items.log').writeAsBytesSync([0xE6, 0x97], mode: FileMode.append);
    files = await KeptFiles.open(folder);
    expect(await names(), ['Item 1', 'Item 2']);
    await files.add(KeptPart([item(1, name: 'New')], [], [event(2, 'item-1')]), mark);
    expect(await names(), ['New', 'Item 2']);
    expect(await files.happened('item-1'), hasLength(2));
  });

  test('closed while a new copy takes the place of the old one', () async {
    for (var moved = 0; moved <= 4; moved++) {
      await files.clear();
      await aCopy();
      await files.add(KeptPart([item(9)], [], []), const KeptMark(after: 'new'), coming: true);
      final coming = Directory('${folder.path}/coming');
      for (final name in ['items', 'usages', 'events']) {
        await File('${coming.path}/$name.log').create();
      }
      File('${coming.path}/whole').writeAsStringSync('');
      // As far as it had come.
      if (moved > 0) file('mark.json').deleteSync();
      for (final name in ['items', 'usages', 'events'].take(moved - 1 < 0 ? 0 : moved - 1)) {
        File('${coming.path}/$name.log').renameSync(file('$name.log').path);
      }
      if (moved == 4) File('${coming.path}/mark.json').renameSync(file('mark.json').path);
      files = await KeptFiles.open(folder);
      expect((await files.mark())!.after, 'new', reason: 'after $moved');
      expect(await names(), ['Item 9'], reason: 'after $moved');
      expect(await files.happened('item-1'), isEmpty, reason: 'after $moved');
      expect(coming.existsSync(), isFalse);
    }
  });

  test('closed before a new copy was whole: the old one is still good', () async {
    await aCopy();
    await files.add(KeptPart([item(9)], [], []), const KeptMark(after: 'items.9'), coming: true);
    files = await KeptFiles.open(folder);
    expect((await files.mark())!.after, 'since.1.a');
    expect(await names(), ['Item 1', 'Item 2']);
  });

  test('a copy that another version of the app wrote is fetched again', () async {
    await aCopy();
    final lines = file('items.log').readAsLinesSync();
    final old = (jsonDecode(lines.first) as Json)..remove('created_at');
    file('items.log').writeAsStringSync('${jsonEncode(old)}\n${lines.last}\n');
    files = await KeptFiles.open(folder);
    expect(await files.mark(), isNull);
  });

  test('a place the server doesn’t know: from the beginning', () async {
    await aCopy();
    await files.add(KeptPart([item(9)], [], []), const KeptMark(after: 'items.9'), coming: true);
    await files.renew();
    for (final these in [files, await KeptFiles.open(folder)]) {
      expect(await these.mark(), isNull);
      expect(await these.coming(), isNull);
    }
  });

  test('replaced rows are thrown out once there are many of them', () async {
    await aCopy();
    int lines() => file('items.log').readAsLinesSync().length;
    for (var n = 0; n < 260; n++) {
      await files.add(KeptPart([item(1, name: 'Name $n')], [], []), mark);
    }
    expect(lines(), 262);
    expect(await names(), ['Name 259', 'Item 2']);
    expect(lines(), 2);
    expect(await names(), ['Name 259', 'Item 2']);
  });

  test('also when nobody ever reads them', () async {
    await aCopy();
    final long = 'x' * 20000;
    for (var n = 0; n < 300; n++) {
      // Now and then the app is closed.
      if (n % 7 == 0) {
        files = await KeptFiles.open(folder);
        await files.mark();
      }
      await files.add(KeptPart([item(1, name: '$long $n')], [], []), mark);
    }
    expect(file('items.log').lengthSync(), lessThan(5 << 20)); // it would have been six
    expect((await files.rows()).items['item-1']!['name'], endsWith(' 299'));
  });

  test('what waits for the server stays, with its photo, until it is forgotten', () async {
    KeptAct act(int n, {List<double> photos = const []}) => KeptAct(
      number: n,
      id: 'act-$n',
      at: DateTime.utc(2026, 12, 29, 10, n),
      method: 'POST',
      path: '/api/v1/collection/items/',
      body: {'id': 'item-$n', 'name': 'Item $n’s'},
      items: {'item-$n': 'Item $n’s'},
      photos: photos,
    );
    await files.keep(act(2));
    await files.keep(
      act(10, photos: [0.75, 1.5]),
      photos: [
        (Uint8List.fromList([1, 2]), Uint8List.fromList([3])),
        (Uint8List.fromList([4]), Uint8List.fromList([5])),
      ],
    );
    await files.keep(act(1));
    // Half of one, from when the phone gave up.
    file('acts/3.json.next').writeAsStringSync('{"num');
    file('acts/4.json').writeAsStringSync('{"num');
    files = await KeptFiles.open(folder);
    var acts = await files.acts();
    expect([for (final act in acts) act.number], [1, 2, 10]);
    expect(acts.first.body['name'], 'Item 1’s');
    expect(acts.first.items, {'item-1': 'Item 1’s'});
    expect(acts.last.at, DateTime.utc(2026, 12, 29, 10, 10));
    expect(acts.last.photos, [0.75, 1.5]);
    expect((await files.photo(acts.last, 1))!.$1, [4]);
    expect(await files.photo(acts.last, 2), isNull);
    final photo = (await files.photo(acts.last))!;
    expect(
      [photo.$1, photo.$2],
      [
        [1, 2],
        [3],
      ],
    );
    expect(await files.photo(acts.first), isNull);

    await files.keep(acts.first.but(sent: true));
    await files.keep(acts[1].but(tries: 2, refused: () => 'No.'));
    acts = await (await KeptFiles.open(folder)).acts();
    expect(
      [for (final act in acts) (act.sent, act.waiting, act.tries, act.refused)],
      [(true, false, 0, null), (false, false, 2, 'No.'), (false, true, 0, null)],
    );

    await files.forget(acts.last);
    expect([for (final act in await files.acts()) act.number], [1, 2]);
    expect(file('acts/10.photo').existsSync(), isFalse);
    expect(file('acts/10.thumb').existsSync(), isFalse);
  });

  test('nothing is left of an account that is gone', () async {
    await aCopy();
    await files.keep(
      KeptAct(
        number: 1,
        id: 'a',
        at: DateTime.utc(2026),
        method: 'DELETE',
        path: '/x/',
        body: const {},
      ),
    );
    await files.clear();
    expect(folder.listSync(recursive: true).whereType<File>(), isEmpty);
    expect(await files.mark(), isNull);
    expect(await files.acts(), isEmpty);
    // And it can begin anew.
    await aCopy();
    expect(await names(), ['Item 1', 'Item 2']);
  });
}
