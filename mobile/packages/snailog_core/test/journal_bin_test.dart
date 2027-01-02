import 'dart:convert';
import 'dart:io';
import 'dart:ui' show instantiateImageCodec;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' show Color, Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_api/api_v1.dart' show VisibilityEnum;
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/recording.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/showing.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/journal_server.dart';

/// What was thrown away and comes back, and what goes somewhere else.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late PretendServer server;
  setUp(() {
    root = Directory.systemTemp.createTempSync('bin');
    server = PretendServer();
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<Shelf> phone(String name) => Shelf.open(Directory('${root.path}/$name'));
  Future<bool> sync(Shelf shelf) => JournalKeeper(shelf, server.client, server.dio).run();

  final roll = allRolls.firstWhere((one) => !endlessRolls.contains(one.id)).id;
  Leaf leaf(String id, {double washi = 100}) => Leaf(
    things: [
      Tape(
        id: 't$id',
        roll: roll,
        width: 15,
        seed: 1,
        line: [const Offset(9, 9), Offset(9 + washi, 9)],
      ),
      Sticker(
        id: id,
        picture: allStickers.first,
        pose: const Pose(Offset(74, 105)),
        size: const Size(20, 20),
      ),
    ],
  );
  Book journal(String id, {BookSize size = BookSize.a5}) => Book(
    id: id,
    name: id,
    size: size,
    cover: const Cover(color: Color(0xFF445566)),
    pages: ['${id}0'],
  );

  /// A journal with pages a, b, c, and an empty one after those.
  Future<Shelf> filled(String name) async {
    final shelf = await phone(name);
    await shelf.addBook(
      Book(
        id: 'j',
        name: 'Trips',
        size: BookSize.a5,
        cover: const Cover(color: Color(0xFF445566)),
        pages: ['a', 'b', 'c', 'empty'],
      ),
    );
    for (final page in ['a', 'b', 'c']) {
      await shelf.write(page, leaf(page));
    }
    await shelf.save();
    return shelf;
  }

  test('a page goes to the bin with all that’s on it, and back to its place', () async {
    final shelf = await filled('one');
    final left = shelf.left(roll, open: const {}, pro: false, on: 'none');
    await shelf.label('b', name: 'At the sea', day: DateTime(2026, 12, 24));
    await shelf.throwPages(['b']);
    expect(shelf.bookById('j')!.pages, ['a', 'c', 'empty']);

    final again = await phone('one');
    final thrown = again.inBin.single;
    expect((thrown.pages.single, thrown.name, thrown.thrown!.from), ('b', 'Trips', 'j'));
    expect(again.daysLeft(thrown), inInclusiveRange(29, 30));
    expect(again.left(roll, open: const {}, pro: false, on: 'none'), left);
    expect(await again.putBack(thrown), isTrue);
    expect(again.bookById('j')!.pages, ['a', 'b', 'c', 'empty']);
    expect((await again.read('b')).things, hasLength(2));
    expect(again.nameOf('b'), 'At the sea');
    expect(again.dayOf('b'), DateTime(2026, 12, 24));
    expect(again.bin, isEmpty);
  });

  test('a tab goes wherever its page goes, also to another phone', () async {
    const tab = PageTab(TabColour.blue, 'Beach');
    final one = await filled('one');
    await one.mark(['b', 'c'], tab);
    final undo = await one.mark(['c'], const PageTab(TabColour.pink));
    await one.label('b', name: 'Sea', day: DateTime(2026, 12, 24));
    await undo();
    expect(one.tabsOn(['a', 'b', 'c']), [(tab, 2)]);
    await one.throwPages(['b']);
    await one.putBack(one.inBin.single);
    await sync(one);

    // Opened again, and on another phone.
    final two = await phone('two');
    await sync(two);
    for (final shelf in [await phone('one'), two]) {
      expect(shelf.markedIn(shelf.bookById('j')!), ['c', 'b']);
      expect((shelf.tabOf('b'), shelf.nameOf('b')), (tab, 'Sea'));
      expect(shelf.dayOf('b'), DateTime(2026, 12, 24));
    }

    // Taken off there, it's off here too.
    await two.mark(['b', 'c'], null);
    await sync(two);
    await sync(one);
    expect(one.markedIn(one.bookById('j')!), isEmpty);
    expect(one.nameOf('b'), 'Sea');

    // A copy is another page: nobody marked that one.
    await one.mark(['c'], tab);
    final (copies, _) = await one.copyPages(['c'], one.bookById('j')!, 0);
    expect(one.tabOf(copies.single), isNull);
  });

  test('several at once, undone', () async {
    final shelf = await filled('one');
    shelf.page = 'c';
    final undo = await shelf.throwPages(['a', 'c']);
    expect(shelf.bookById('j')!.pages, ['b', 'empty']);
    expect(shelf.page, 'empty');
    expect(shelf.inBin, hasLength(2));
    await undo();
    expect(shelf.bookById('j')!.pages, ['a', 'b', 'c', 'empty']);
    expect(shelf.bin, isEmpty);
    // All of them: a journal isn't without a page.
    final all = await shelf.throwPages(['a', 'b', 'c', 'empty']);
    expect(shelf.bookById('j')!.pages, hasLength(1));
    await all();
    expect(shelf.bookById('j')!.pages.take(4), ['a', 'b', 'c', 'empty']);
  });

  test('a journal goes there with all its pages, and back', () async {
    final shelf = await filled('one');
    final book = shelf.bookById('j')!;
    await shelf.write(book.front, leaf('front'));
    await shelf.throwBook(book);
    expect(shelf.books.map((one) => one.id), isNot(contains('j')));
    expect(shelf.current.pages, contains(shelf.page));
    final again = await phone('one');
    expect(again.inBin.single.pages, ['a', 'b', 'c', 'empty']);
    expect(again.inBin.single.decorated, isTrue);
    // A page of it that was there before has nowhere to go to by itself.
    expect(await again.putBack(again.inBin.single), isTrue);
    expect(again.bookById('j')!.pages, ['a', 'b', 'c', 'empty']);
  });

  test('a page whose journal is gone goes to another one, as large as fits there', () async {
    final shelf = await filled('one');
    await shelf.addBook(journal('small', size: BookSize.a6));
    await shelf.throwPages(['a']);
    await shelf.throwBook(shelf.bookById('j')!);
    final page = shelf.inBin.firstWhere((one) => one.isOnePage);
    expect(await shelf.putBack(page), isFalse);
    expect(shelf.inBin, contains(page));
    final small = shelf.bookById('small')!;
    expect(await shelf.putBack(page, into: small), isTrue);
    // Before the empty page that a new one is begun on.
    expect(small.pages, ['a', 'small0']);
    final sticker = (await shelf.read('a')).things.last as Sticker;
    expect(sticker.pose.at.dx, closeTo(52.5, 0.01));
    expect(sticker.pose.scale, closeTo(148 / 210, 0.001));
  });

  test('gone for good: nothing of it is left, and its washi is used up', () async {
    final shelf = await filled('one');
    final left = shelf.left(roll, open: const {}, pro: false, on: 'none');
    await shelf.label('b', name: 'Sea', day: null);
    await shelf.throwPages(['b']);
    await shelf.burn(shelf.inBin);
    final again = await phone('one');
    expect(again.bin, isEmpty);
    expect(again.labels, isEmpty);
    expect(again.changedAt('b'), isNull);
    expect(again.left(roll, open: const {}, pro: false, on: 'none'), closeTo(left, 0.01));
  });

  test('a page that others see leaves the feed, and is there again when that’s undone', () async {
    final shelf = await filled('one');
    await shelf.showPage('a', words: 'Hi', tags: const [], more: ['b', 'c']);
    await shelf.post(
      'a',
      shelf.posts['a']!.but(
        photo: 'shown_a_1',
        more: [(page: 'b', photo: 'shown_a_2'), (page: 'c', photo: 'shown_a_3')],
      ),
    );
    final undo = await shelf.throwPages(['b']);
    expect(shelf.posts['a']!.more.map((one) => one.page), ['c']);
    await undo();
    expect(shelf.posts['a']!.more, [
      (page: 'b', photo: null), // made anew
      (page: 'c', photo: 'shown_a_3'),
    ]);

    final back = await shelf.throwPages(['a']);
    expect(shelf.posts['a']!.isForOthers, isFalse);
    expect(shelf.posts['a']!.creation, isNotNull, reason: 'its likes stay');
    expect(shelf.hostOf('b'), isNull);
    await back();
    expect(shelf.posts['a']!.isShown, isTrue);
    expect(shelf.hostOf('b'), 'a');
  });

  test('pages move in their journal and to another one, and that’s undone', () async {
    final shelf = await filled('one');
    final book = shelf.bookById('j')!;
    final undo = await shelf.movePages(['c', 'a'], book, 1);
    expect(book.pages, ['b', 'c', 'a', 'empty']);
    await undo();
    expect(book.pages, ['a', 'b', 'c', 'empty']);

    await shelf.addBook(journal('small', size: BookSize.a6));
    final small = shelf.bookById('small')!;
    shelf
      ..book = 'j'
      ..page = 'b';
    final text = (await shelf.read('b')).text;
    final back = await shelf.movePages(['a', 'b', 'c', 'empty'], small, 0);
    expect(small.pages, ['a', 'b', 'c', 'empty', 'small0']);
    expect(book.pages, hasLength(1));
    expect((shelf.book, shelf.page), ('small', 'b'));
    expect((await shelf.read('b')).text, isNot(text));
    await back();
    expect(book.pages.take(4), ['a', 'b', 'c', 'empty']);
    expect((await shelf.read('b')).text, text);
    expect((shelf.book, shelf.page), ('j', 'b'));
  });

  test('a copy is a page of its own; without PRO it needs its own washi', () async {
    final shelf = await filled('one');
    final book = shelf.bookById('j')!;
    double left() => shelf.left(roll, open: const {}, pro: false, on: 'none');
    final before = left();
    await shelf.label('a', name: 'Habits', day: DateTime(2026, 1, 2));
    await shelf.letSee('a', VisibilityEnum.public);
    final ([copy], undo) = await shelf.copyPages(['a'], book, 1);
    expect(book.pages, ['a', copy, 'b', 'c', 'empty']);
    final (one, two) = (await shelf.read('a'), await shelf.read(copy));
    expect(two.things.map((thing) => thing.runtimeType), one.things.map((it) => it.runtimeType));
    expect(two.things.first.id, isNot(one.things.first.id));
    expect(shelf.nameOf(copy), 'Habits');
    expect(shelf.dayOf(copy)!.year, DateTime.now().year);
    expect(shelf.sightOf(copy) == VisibilityEnum.public, isFalse);
    expect(left(), closeTo(before - 100, 0.01));
    await undo();
    expect(book.pages, ['a', 'b', 'c', 'empty']);
    expect(left(), closeTo(before, 0.01));

    expect(shelf.lackingFor(['a', 'b']), isNull);
    await shelf.write('c', leaf('c', washi: 1650));
    expect(shelf.lackingFor(['a', 'b']), roll);
    expect(shelf.lackingFor(['a']), isNull);
  });

  test('all of it on two phones', () async {
    final one = await filled('one');
    await one.addBook(journal('k'));
    await one.write('k0', leaf('k'));
    expect(await sync(one), isTrue);
    final two = await phone('two');
    expect(await sync(two), isTrue);
    expect(two.bookById('j')!.pages, ['a', 'b', 'c', 'empty']);

    // Offline: a page thrown away here, another one moved there, and one written on in the bin.
    await one.throwPages(['a']);
    await one.label('b', name: 'Sea', day: null);
    await two.movePages(['b'], two.bookById('k')!, 0);
    await two.write('a', leaf('a2'));
    expect(await sync(one), isTrue);
    expect(await sync(two), isTrue);
    expect(await sync(one), isTrue);
    for (final shelf in [one, two]) {
      expect(shelf.bookById('j')!.pages, ['c', 'empty']);
      expect(shelf.bookById('k')!.pages, ['b', 'k0']);
      expect(shelf.inBin.single.pages, ['a']);
      expect((await shelf.read('a')).things.last.id, 'a2');
      expect(shelf.nameOf('b'), 'Sea');
      expect((await shelf.read('b')).things, isNotEmpty);
    }

    // Put back on one; nothing of it is lost on the other.
    await two.putBack(two.inBin.single);
    expect(await sync(two), isTrue);
    expect(await sync(one), isTrue);
    expect(one.bookById('j')!.pages, ['a', 'c', 'empty']);
    expect(one.bin, isEmpty);
    expect((await one.read('a')).things.last.id, 'a2');

    // Moved to different journals at the same time: it's in one of them, the same on both.
    await one.addBook(journal('l'));
    await one.movePages(['a'], one.bookById('l')!, 0);
    await two.movePages(['a'], two.bookById('k')!, 0);
    expect(await sync(one), isTrue);
    expect(await sync(two), isTrue);
    expect(await sync(one), isTrue);
    expect(await sync(two), isTrue);
    expect(one.books.where((book) => book.pages.contains('a')), hasLength(1));
    expect(one.bookOf('a')!.id, two.bookOf('a')!.id);
    expect((await two.read('a')).things.last.id, 'a2');

    // Thrown away on one, and moved on the other: it's not lost, and not twice.
    await one.throwPages(['c']);
    await two.movePages(['c'], two.bookById('k')!, 0);
    await sync(one);
    await sync(two);
    await sync(one);
    for (final shelf in [one, two]) {
      expect(shelf.bookOf('c')?.id, 'k');
      expect(shelf.inBin, isEmpty);
      expect((await shelf.read('c')).things, isNotEmpty);
    }
    // Emptying the bin doesn't touch what's in a journal.
    await one.burn([...one.bin]);
    await sync(one);
    await sync(two);
    expect((await two.read('c')).things, isNotEmpty);
  });

  test('a page that ended up in no journal is found in the bin', () async {
    final one = await filled('one');
    await sync(one);
    final two = await phone('two');
    await sync(two);
    two.bookById('j')!.pages.remove('b');
    await two.save();
    await sync(two);
    expect(two.inBin.single.pages, ['b']);
    await sync(one);
    expect(one.inBin.single.pages, ['b']);
    expect((await one.read('b')).things, isNotEmpty);
  });

  test('burnt without internet, told later', () async {
    final one = await filled('one');
    await sync(one);
    server.offline = true;
    await one.throwPages(['b']);
    await one.burn(one.inBin);
    await expectLater(sync(one), throwsA(isA<DioException>()));
    server.offline = false;
    final again = await phone('one');
    expect(again.burnt, contains('b'));
    expect(await sync(again), isTrue);
    expect(again.burnt, isEmpty);
    expect(server.pages.keys, isNot(contains('b')));
    expect(again.bookById('j')!.pages, ['a', 'c', 'empty']);
  });

  test('the day of a page is when something was first put on it', () async {
    final shelf = await phone('one');
    // Waiting there, empty, since the 3rd of March 2026.
    final at = DateTime(2026, 3, 3).microsecondsSinceEpoch.toRadixString(36);
    final page = '${at}abc';
    expect(shelf.dayOf(page), DateTime(2026, 3, 3));
    shelf.beginsNow(page);
    final now = DateTime.now();
    expect(shelf.dayOf(page), DateTime(now.year, now.month, now.day));
    await shelf.label(page, name: '', day: DateTime(2026, 3, 3));
    expect(shelf.labels, isEmpty, reason: 'that’s the day it was anyway');
  });

  test('what goes with a page is shown as large as its own journal is', () async {
    final shelf = await filled('one');
    await shelf.addBook(journal('wide', size: BookSize.square));
    await shelf.showPage('a', words: '', tags: [], more: ['b']);
    expect(await shelf.renewShown('a', BookSize.a5), isTrue);
    await shelf.movePages(['b'], shelf.bookById('wide')!, 0);
    expect(shelf.posts['a']!.more.single.page, 'b', reason: 'still in the same post');
    expect(await shelf.renewShown('a', BookSize.a5), isTrue);
    Future<double> shape(String name) async {
      final codec = await instantiateImageCodec(await shelf.stickerFile(name).readAsBytes());
      final image = (await codec.getNextFrame()).image;
      final shape = image.width / image.height;
      image.dispose();
      return shape;
    }

    final [first, second] = shelf.posts['a']!.names;
    expect(await shape(first), closeTo(148 / 210, 0.01));
    expect(await shape(second), closeTo(1, 0.01));
  });

  test('how a page was made fits the journal it went to', () {
    List<int> piece(int began, Size size, Map<String, Object?> event) => gzip.encode(
      utf8.encode(
        jsonEncode({
          'began': began,
          'size': [size.width, size.height],
          'events': [event],
        }),
      ),
    );
    final before = leaf('x').things.last as Sticker;
    final after = fittedThing(before, BookSize.a5.page, BookSize.a6.page);
    final recording = Recording.of([
      piece(1000, BookSize.a5.page, {
        't': 100,
        's': [before.toJson()],
      }),
      piece(9000, BookSize.a6.page, {
        't': 100,
        'all': true,
        's': [after.toJson()],
      }),
    ])!;
    expect(recording.size, BookSize.a6.page);
    // From the beginning on it's where it ended up.
    final early = recording.atTime(2000).things.single as Sticker;
    expect(early.pose.at.dx, closeTo(52.5, 0.01));
    expect(early.pose.scale, closeTo((after as Sticker).pose.scale, 0.001));
    expect(recording.at(1).things, hasLength(1));
  });
}
