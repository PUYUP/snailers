import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snailog_api/api_v1.dart' show JournalClient, PageWriteRequest, VisibilityEnum;
import 'package:snailog_core/src/features/canvas/colour_sheet.dart';
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/merge.dart';
import 'package:snailog_core/src/features/canvas/recording.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/showing.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/journal_server.dart';
import 'support/tear.dart';

/// To run all of it against a real server: its address, and a file with an access token of a
/// new account on each line, at least one for every test.
const _address = String.fromEnvironment('JOURNAL_SERVER');
const _tokens = String.fromEnvironment('JOURNAL_TOKENS');
final _accounts = _address.isEmpty ? <String>[] : File(_tokens).readAsLinesSync();

void main() {
  late Directory root;
  late PretendServer server;
  late JournalClient client;
  late Dio storage;

  setUp(() {
    root = Directory.systemTemp.createTempSync('keeper');
    server = PretendServer();
    client = server.client;
    storage = server.dio;
    if (_address.isNotEmpty) {
      HttpOverrides.global = null;
      final token = _accounts.removeLast();
      client = JournalClient(
        Dio(BaseOptions(baseUrl: _address, headers: {'Authorization': 'Bearer $token'})),
      );
      storage = Dio();
    }
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// One phone picked up after the other: what's on the shelf is only of the one in hand.
  Future<Shelf> phone(String name) => Shelf.open(Directory('${root.path}/$name'));
  Future<bool> sync(Shelf shelf) => JournalKeeper(shelf, client, storage).run();

  Words words(String id, String text, {double y = 50}) => Words(
    id: id,
    text: text,
    style: const WordStyle(),
    pose: Pose(Offset(70, y)),
    size: const Size(60, 20),
  );
  Sticker heart(String id, {double x = 40}) => Sticker(
    id: id,
    picture: allStickers.first,
    pose: Pose(Offset(x, 90), turn: 0.3),
    size: const Size(20, 20),
  );
  Uint8List png({bool chatty = false}) {
    final picture = img.Image(width: 40, height: 30, numChannels: 4);
    img.fill(picture, color: img.ColorRgba8(200, 30, 30, 120));
    if (chatty) picture.textData = {'Comment': 'at home'};
    return img.encodePng(picture);
  }

  String told(Leaf leaf) => jsonEncode(leaf.toJson());

  test('a page for others goes there with its picture, and only there', () async {
    final one = await phone('one');
    final page = await one.append(one.current, Leaf(things: [heart('h')]));
    final other = await one.append(one.current, Leaf(things: [words('w', 'Dear diary')]));
    await one.showPage(page, words: 'At the sea', tags: ['beach'], more: [other], making: true);
    final photo = 'shown_${page}_0123456789ab', second = 'shown_${page}_ba9876543210';
    final all = [
      for (final name in [photo, second]) ...[name, '${name}_s'],
    ];
    for (final id in all) {
      await one.stickerFile(id).writeAsBytes(img.encodeJpg(img.Image(width: 64, height: 90)));
    }
    await one.post(
      page,
      one.posts[page]!.but(
        photo: photo,
        more: [(page: other, photo: second)],
        layouts: [null, layoutOf(await one.read(other), one.current.size)],
      ),
    );
    expect(await sync(one), isTrue);
    if (_address.isEmpty) expect(server.files.keys, containsAll(all));
    final post = one.posts[page]!.toJson();
    final two = await phone('two');
    expect(await sync(two), isTrue);
    expect(two.posts[page]!.toJson(), post);
    expect(two.stickerFile(photo).existsSync(), isFalse);
    await two.letSee(page, VisibilityEnum.private);
    await two.tear(two.current.pages.first);
    await sync(two);
    final again = await phone('one');
    expect(await sync(again), isTrue);
    expect(again.sightOf(page) == VisibilityEnum.public, isFalse);
  });

  test('how a page was made goes there, with what was thrown away', () async {
    final one = await phone('one');
    final page = one.page;
    await one.stickerFile('photo_gone').writeAsBytes(png());
    final gone = Photo(
      id: 'p',
      picture: 'photo_gone',
      pose: const Pose(Offset(60, 60)),
      size: const Size(40, 30),
    );
    final events = [
      {
        't': 10,
        's': [gone.toJson()],
      },
      {
        't': 900,
        'r': ['p'],
        's': [heart('h').toJson()],
      },
    ];
    await one.write(page, Leaf(things: [heart('h')]));
    await one.save();
    final key = '${page}_abc';
    await one.keepRecording(
      page,
      key,
      jsonEncode({
        'v': 1,
        'began': 1000,
        'size': [148, 210],
        'pictures': ['photo_gone'],
        'events': events,
      }),
      until: 'x',
    );
    // Still being written: later.
    one.recording.add(key);
    expect(await sync(one), isTrue);
    expect((await client.journalRecordingsRetrieve(page: page)).pieces, isEmpty);
    one.recording.clear();
    expect(await sync(one), isTrue);
    final there = await client.journalRecordingsRetrieve(page: page);
    expect(there.pieces.single.key, key);
    expect(there.pictures.single.name, 'photo_gone');
    final recording = Recording.of([base64Decode(there.pieces.single.data)])!;
    expect(recording.at(1).things.single.id, 'h');
    final calls = server.calls;
    await sync(one);
    // What's new, and how long everything took: that once each time the app starts.
    server.times['${page}_other'] = 90;
    await sync(one);
    expect(server.calls - calls, lessThan(5), reason: 'not again');
    expect(one.secondsOn(page), 90);
  });

  test('a photo that’s on no page any more leaves the phone, but not the server', () async {
    final one = await phone('one');
    Photo photo(String id, String picture) =>
        Photo(id: id, picture: picture, pose: const Pose(Offset(60, 60)), size: const Size(40, 30));
    final jpeg = img.encodeJpg(img.Image(width: 64, height: 48));
    final [stays, goes, fresh, mine] = [for (var i = 0; i < 4; i++) await one.addPhoto(jpeg)];
    final page = await one.append(
      one.current,
      Leaf(things: [photo('a', stays), photo('b', goes), photo('c', fresh)]),
    );
    final sticker = await one.addSticker(png(), 0.75);
    expect(await sync(one), isTrue);
    await one.write(page, Leaf(things: [photo('a', stays)]));
    final before = DateTime.now().subtract(const Duration(days: 3));
    for (final id in [stays, goes, mine, sticker.id]) {
      one.stickerFile(id).setLastModifiedSync(before);
    }
    bool here(String id) => one.stickerFile(id).existsSync();
    // Someone is still at it: they can take it back.
    one.hold(page);
    await sync(one);
    expect(here(goes), isTrue);
    one.release(page);
    final keeper = JournalKeeper(one, client, storage);
    expect(await keeper.run(), isTrue);
    expect(here(goes), isFalse);
    expect(here(stays), isTrue);
    expect(here(sticker.id), isTrue);
    expect(here(fresh), isTrue, reason: 'it was there just now');
    expect(here(mine), isTrue, reason: 'the server doesn’t have it');
    expect(await keeper.bring(goes), isTrue, reason: 'for how the page was made');
  });

  test('everything is on the next phone', () async {
    final one = await phone('one');
    final book = one.current;
    final sticker = await one.addSticker(png(), 0.75);
    final stamp = await one.addStamp(png());
    final photo = await one.addPhoto(img.encodeJpg(img.Image(width: 64, height: 48)));
    final cover = await one.addCover(png());
    await one.keepWashi(
      OwnWashi(id: 'own_a', color: const Color(0xFF99AA77), pictures: [sticker.id]),
    );
    await one.keepPaper(
      const PhotoPaper(id: 'paper_a', average: Color(0xFFCCBBAA), strength: 0.4),
      png: png(),
    );
    await one.keepLayout(
      Layout(id: 'l', name: 'Week', size: book.size.page, things: [words('w', 'Mon')]),
    );
    await one.retag(sticker.id, ['cat', 'autumn']);
    await one.dress(
      book,
      name: 'Harian',
      cover: const Cover(
        color: Color(0xFF336655),
        print: CoverPrint.dots,
      ).withPhoto(cover, source: cover, part: const Rect.fromLTRB(0, 0, 1, 0.5)),
    );
    ownColours.add(const Color(0xFF123456));
    final leaf = Leaf(
      paper: const Paper(photo: 'paper_a', ruling: Ruling.lines),
      things: [
        const Tape(
          id: 't',
          roll: 'own_a',
          width: 15,
          seed: 987654321,
          line: [Offset(1.25, 2.5), Offset(100, 7)],
        ),
        heart('h'),
        words('w', 'Halo\n🐌'),
        Photo(
          id: 'p',
          picture: photo,
          look: PhotoLook.polaroid,
          part: const Rect.fromLTRB(0.1, 0.2, 0.9, 1),
          pose: const Pose(Offset(70, 150), turn: -0.1234, scale: 1.5),
          size: const Size(50, 60),
          locked: true,
        ),
        Ink.drawn('i', [
          Stroke(
            nib: Nib.stamp,
            color: const Color(0xFF001122),
            size: 1,
            points: const [Offset(20, 20), Offset(30.5, 41)],
            print: stamp,
          ),
          Stroke(
            nib: Nib.pen,
            color: const Color(0xFF001122),
            size: 1,
            points: const [Offset(20, 20), Offset(30.5, 41)],
            pressures: const [0.2, 0.9],
          ),
        ]),
      ],
    );
    final page = await one.append(book, leaf);
    await one.write(book.front, Leaf(things: [heart('c')]));
    expect(await sync(one), isTrue);
    final all = one.told;

    final two = await phone('two');
    expect(await sync(two), isTrue);
    expect(two.told, all);
    expect(two.books.single.pages, book.pages, reason: 'the empty book it came with is gone');
    expect(two.current.decorated, isTrue);
    expect(told(await two.read(page)), told(await one.read(page)));
    expect(two.tapeOn(page), one.tapeOn(page));
    for (final id in [sticker.id, stamp, photo, cover, 'paper_a']) {
      expect(two.stickerFile(id).existsSync(), isTrue, reason: id);
    }
    expect((await phone('two')).told, all, reason: 'kept on that phone, too');
  });

  test('a book nobody touched stays where it is', () async {
    expect(await sync(await phone('one')), isTrue);
    expect((await client.journalChangesRetrieve(after: 0)).changes, isEmpty);
  });

  test('only what changed goes, and nothing when nothing did', () async {
    final one = await phone('one');
    final page = await one.append(one.current, Leaf(things: [heart('a'), words('b', 'x')]));
    await sync(one);
    final before = (await client.journalChangesRetrieve(after: 0)).revision;
    await one.write(page, Leaf(things: [heart('a'), words('b', 'y')]));
    await sync(await phone('one'));
    expect((await client.journalChangesRetrieve(after: 0)).revision, before + 1);
    if (_address.isEmpty) {
      expect(server.pageWrites.last['things'], hasLength(1));
      expect(server.pageWrites.last['order'], ['a', 'b']);
    }
    await sync(await phone('one'));
    expect((await client.journalChangesRetrieve(after: 0)).revision, before + 1);
  });

  test('the same page changed on two phones: both are on it', () async {
    final one = await phone('one');
    final page = await one.append(
      one.current,
      Leaf(things: [heart('a'), words('b', 'x'), heart('c')]),
    );
    await sync(one);
    final two = await phone('two');
    await sync(two);
    // Without internet on the first: `b` is rewritten, `c` taken off, `d` is new.
    await (await phone('one'))
        .write(page, Leaf(things: [heart('a'), words('b', 'one'), words('d', 'new')]));
    // On the second `a` is moved, and `e` is put below everything.
    await two.write(
      page,
      Leaf(
        paper: const Paper(ruling: Ruling.grid),
        things: [heart('e'), heart('a', x: 99), words('b', 'x'), heart('c')],
      ),
    );
    expect(await sync(two), isTrue);
    expect(await sync(await phone('one')), isTrue);
    expect(await sync(await phone('two')), isTrue);
    for (final name in ['one', 'two']) {
      final leaf = await (await phone(name)).read(page);
      expect(leaf.things.map((thing) => thing.id), ['e', 'a', 'b', 'd'], reason: name);
      expect((leaf.things[1] as Sticker).pose.at.dx, 99, reason: name);
      expect((leaf.things[2] as Words).text, 'one', reason: name);
      expect(leaf.paper.ruling, Ruling.grid, reason: name);
    }
  });

  test('pages, a book and stickers from two phones', () async {
    final one = await phone('one');
    final first = await one.append(one.current, Leaf(things: [heart('a')]));
    final torn = await one.append(one.current, Leaf(things: [heart('b')]));
    final gone = await one.addSticker(png(), 1);
    await sync(one);
    final two = await phone('two');
    await sync(two);

    final offline = await phone('one');
    final mine = await offline.append(offline.current, Leaf(things: [heart('m')]));
    await offline.dress(offline.current, name: 'Baru', cover: offline.current.cover);
    await offline.dropSticker(offline.stickers.single);

    final theirs = await two.append(two.current, Leaf(things: [heart('t')]));
    await two.tear(torn);
    final kept = await two.addSticker(png(), 1);
    await sync(two);
    expect(await sync(await phone('one')), isTrue);
    expect(await sync(await phone('two')), isTrue);
    for (final name in ['one', 'two']) {
      final shelf = await phone(name);
      expect(shelf.current.name, 'Baru', reason: name);
      expect(shelf.current.pages.toSet(), containsAll([first, mine, theirs]), reason: name);
      expect(shelf.current.pages, isNot(contains(torn)), reason: name);
      expect(shelf.changedAt(torn), isNull, reason: name);
      expect(shelf.stickers.map((one) => one.id), [kept.id], reason: '$name, not ${gone.id}');
      expect((await shelf.read(theirs)).things.single.id, 't', reason: name);
    }
    expect((await phone('one')).current.pages, (await phone('two')).current.pages);
  });

  test('a book thrown away on another phone', () async {
    final one = await phone('one');
    await one.append(one.current, Leaf(things: [heart('a')]));
    final added = Book(
      id: 'other',
      name: 'Trips',
      size: BookSize.b6,
      cover: const Cover(color: Color(0xFF445566)),
      pages: ['only'],
    );
    await one.addBook(added);
    await one.write('only', Leaf(things: [heart('o')]));
    await sync(one);
    final two = await phone('two');
    await sync(two);
    expect(two.books, hasLength(2));
    await two.throwBook(two.bookById('other')!);
    expect(two.books, hasLength(1));
    await sync(two);
    final again = await phone('one');
    expect(again.book, 'other');
    expect(await sync(again), isTrue);
    expect(again.books, hasLength(1));
    expect(again.current.pages, contains(again.page));
    expect(again.inBin.single.pages, ['only']);
    expect((await again.read('only')).things.single.id, 'o');
    await again.burn(again.inBin);
    expect(again.changedAt('only'), isNull);
    expect(await sync(again), isTrue);
    expect(again.burnt, isEmpty);
    final last = await phone('two');
    expect(await sync(last), isTrue);
    expect(last.bin, isEmpty);
    expect(last.changedAt('only'), isNull);
  });

  test('a page that someone has in hand is left alone until it’s put down', () async {
    final one = await phone('one');
    final page = await one.append(one.current, Leaf(things: [heart('a')]));
    await sync(one);
    final two = await phone('two');
    await sync(two);
    await two.write(page, Leaf(things: [heart('a'), heart('two')]));
    await sync(two);
    final shelf = await phone('one');
    shelf.hold(page);
    await shelf.write(page, Leaf(things: [heart('a'), heart('one')]));
    expect(await sync(shelf), isFalse);
    expect((await shelf.read(page)).things, hasLength(2));
    shelf.release(page);
    expect(await sync(shelf), isTrue);
    expect((await shelf.read(page)).things.map((one) => one.id), containsAll(['a', 'one', 'two']));
  });

  test('a phone whose books can’t be read any more gets them back', () async {
    final one = await phone('one');
    final page = await one.append(one.current, Leaf(things: [heart('a')]));
    await sync(one);
    File('${root.path}/one/shelf.json').writeAsStringSync('{"books": [');
    final broken = await phone('one');
    expect(broken.anew, isTrue);
    expect(await sync(broken), isTrue);
    expect(broken.books.single.pages, contains(page));
    File('${root.path}/one/page_$page.json').writeAsStringSync('[');
    final again = await phone('one');
    expect(await sync(again), isTrue);
    expect((await again.read(page)).things.single.id, 'a');
  });

  test('something of a newer app stays on the page', () async {
    final one = await phone('one');
    final page = await one.append(one.current, Leaf(things: [heart('a'), heart('b')]));
    await sync(one);
    final now = await client.journalPagesRetrieve(key: page);
    await client.journalPagesUpdate(
      key: page,
      body: PageWriteRequest(
        base2: now.revision,
        paper: now.paper,
        order: ['a', 'z', 'b'],
        things: [
          {'id': 'z', 'kind': 'hologram', 'beams': 3},
        ],
      ),
    );
    final again = await phone('one');
    await sync(again);
    await again.write(page, Leaf(things: [heart('a', x: 5), heart('b'), heart('c')]));
    expect(await sync(again), isTrue);
    final things = (await client.journalPagesRetrieve(key: page)).things;
    expect(things.map((one) => one['id']), ['a', 'z', 'b', 'c']);
    expect(things[1], {'id': 'z', 'kind': 'hologram', 'beams': 3});
  });

  test('a picture that says too much is told to be quiet', () async {
    final one = await phone('one');
    final sticker = await one.addSticker(png(chatty: true), 1);
    expect(isPlainPng(one.stickerFile(sticker.id).readAsBytesSync()), isFalse);
    expect(await sync(one), isTrue);
    final two = await phone('two');
    await sync(two);
    final got = two.stickerFile(sticker.id).readAsBytesSync();
    expect(isPng(got) && isPlainPng(got), isTrue);
  });

  test('without internet nothing is lost, and it goes on where it was', () async {
    final one = await phone('one');
    final page = await one.append(one.current, Leaf(things: [heart('a')]));
    server.offline = true;
    await expectLater(sync(one), throwsA(isA<DioException>()));
    server.offline = false;
    expect(await sync(one), isTrue);
    expect(server.pages[page]!.$3.keys, ['a']);
    // Another server, or one that starts anew: it gets everything again.
    server
      ..revision = 0
      ..kept.clear()
      ..pages.clear();
    expect(await sync(one), isTrue);
    expect(server.pages[page]!.$3.keys, ['a']);
    expect(server.kept.keys, contains('book ${one.book}'));
  }, skip: _address.isNotEmpty);

  Photo photo(String id, String picture) =>
      Photo(id: id, picture: picture, pose: const Pose(Offset(60, 60)), size: const Size(40, 30));

  test('hundreds of pages come many at a time, the last ones first', () async {
    final one = await phone('one');
    final jpeg = img.encodeJpg(img.Image(width: 64, height: 48));
    final (pages, photos) = (<String>[], <String>[]);
    for (var i = 0; i < 130; i++) {
      photos.add(await one.addPhoto(jpeg));
      pages.add(
        await one.append(one.current, Leaf(things: [words('w', 'Page $i'), photo('p', photos[i])])),
      );
    }
    expect(await sync(one), isTrue);
    final calls = server.calls;
    expect(await sync(one), isTrue);
    expect(server.calls - calls, lessThan(4), reason: 'nothing changed');

    final two = await phone('two');
    server.pagesAtOnce = 15;
    final before = server.calls;
    // Not while somebody has a page in hand.
    final keeper = JournalKeeper(two, client, storage);
    two.hold('another');
    await keeper.run();
    expect(two.books.single.fresh, isTrue);
    two.release('another');
    server.offline = true;
    await expectLater(keeper.run(), throwsA(isA<DioException>()));
    server.offline = false;
    final rang = <int>[];
    two.arrived.addListener(() => rang.add(two.coming.length));
    expect(await keeper.run(), isTrue);
    expect(rang.first, 130, reason: 'the book is there before what’s on its pages');
    expect(two.coming, isEmpty);
    expect(server.calls - before, lessThan(130), reason: 'pages and pictures come together');
    for (final (index, page) in pages.indexed) {
      expect((await two.read(page)).things, hasLength(2), reason: '$index');
    }
    bool here(int index) => two.has(photos[index]);
    expect([for (var i = 70; i < 130; i++) here(i)], everyElement(isTrue));
    expect(here(0), isFalse, reason: 'it comes when somebody looks at that page');
    final asked = server.calls;
    expect(await Future.wait([for (var i = 0; i < 5; i++) keeper.bring(photos[i])]), [
      for (var i = 0; i < 5; i++) isTrue,
    ]);
    expect(server.calls - asked, 6, reason: 'one question for all five');
    expect([for (var i = 0; i < 5; i++) here(i)], everyElement(isTrue));
    expect(await sync(two), isTrue);
  }, skip: _address.isNotEmpty);

  test('a page that’s still to come is there when somebody opens it', () async {
    final one = await phone('one');
    final [first, second] = [
      for (final id in ['a', 'b']) await one.append(one.current, Leaf(things: [heart(id)])),
    ];
    await sync(one);
    final two = await phone('two');
    final keeper = JournalKeeper(two, client, storage);
    // The books come, and then someone takes a page in hand.
    two.arrived.addListener(() => two.hold('another'));
    expect(await keeper.run(), isFalse);
    expect(two.coming, {first, second});
    await two.onComing!(second);
    expect(two.coming, {first});
    expect((await two.read(second)).things.single.id, 'b');
    two.hold(first);
    await two.onComing!(first);
    expect(two.coming, {first}, reason: 'something is being done to it right now');
    keeper.close();
    expect(two.onComing, isNull);
    expect(two.onMissing, isNull);
  });

  test('one picture that can’t be brought doesn’t hold up the rest', () async {
    final one = await phone('one');
    final jpeg = img.encodeJpg(img.Image(width: 64, height: 48));
    final all = [for (var i = 0; i < 12; i++) await one.addPhoto(jpeg)];
    await one.append(
      one.current,
      Leaf(things: [for (final (index, id) in all.indexed) photo('p$index', id)]),
    );
    final key = '${one.page}_abc';
    Future<void> record(String picture) => one.keepRecording(
      one.page,
      key,
      jsonEncode({
        'v': 1,
        'began': 1000,
        'size': [148, 210],
        'pictures': [picture],
        'events': <Object?>[],
      }),
      until: 'x',
    );
    await record(all[1]);
    server
      ..sour[all[1]] = 503
      ..refused.add(all[2]);
    final keeper = JournalKeeper(one, client, storage);
    expect(await keeper.run(), isFalse);
    expect(keeper.left, isTrue, reason: 'it’s to be tried again');
    expect(server.files.keys.toSet(), {...all}..remove(all[1]));
    expect(server.kept.keys.where((name) => name.startsWith('picture ')), hasLength(10));
    expect(server.recordings, isEmpty, reason: 'it would be played without that picture');
    server.sour.clear();
    expect(await keeper.run(), isFalse, reason: 'one is refused for good');
    expect(keeper.left, isFalse);
    expect(server.kept.keys.where((name) => name.startsWith('picture ')), hasLength(11));
    expect(server.recordings[one.page]!.keys, [key]);

    server.sour[all[0]] = 404;
    final two = await phone('two');
    expect(await sync(two), isTrue);
    expect(
      [for (final id in all) two.has(id)],
      [for (final (index, _) in all.indexed) index != 0 && index != 2],
    );
  }, skip: _address.isNotEmpty);

  test('paper that was made anew looks like that everywhere', () async {
    Uint8List plain(int side) => img.encodePng(img.Image(width: side, height: side));
    const paper = PhotoPaper(id: 'paper_a', average: Color(0xFFCCBBAA), strength: 0.4);
    final one = await phone('one');
    await one.keepPaper(paper, png: plain(40));
    await sync(one);
    // An app from before kept its name, and the server never heard of the new picture.
    await one.keepPaper(paper, png: plain(90));
    final kept = File('${root.path}/one/kept.json');
    kept.writeAsStringSync(kept.readAsStringSync().replaceFirst('"healed":true,', ''));
    final again = await phone('one');
    expect(await sync(again), isTrue);
    final name = again.papers.single.picture;
    expect(name, isNot('paper_a'));
    expect(kept.readAsStringSync(), contains('"healed":true'));
    final two = await phone('two');
    await sync(two);
    expect(two.papers.single.picture, name);
    expect(two.stickerFile(name).readAsBytesSync(), plain(90));
    // And one made anew from then on.
    await two.keepPaper(
      const PhotoPaper(
        id: 'paper_a',
        picture: 'paper_b',
        average: Color(0xFFCCBBAA),
        strength: 0.4,
      ),
      png: plain(70),
    );
    await sync(two);
    final last = await phone('one');
    await sync(last);
    expect(last.papers.single.picture, 'paper_b');
    expect(last.stickerFile('paper_b').readAsBytesSync(), plain(70));
    // One that's the same on both sides stays what it is.
    kept.writeAsStringSync(kept.readAsStringSync().replaceFirst('"healed":true,', ''));
    await sync(await phone('one'));
    expect((await phone('one')).papers.single.picture, 'paper_b');
  });

  test('lists brought together', () {
    expect(mergeLists(['a', 'b', 'c'], ['a', 'b', 'c', 'd'], ['c', 'a', 'b']), [
      'c',
      'a',
      'b',
      'd',
    ]);
    expect(mergeLists(['a', 'b'], ['b'], ['a', 'x', 'b']), ['x', 'b']);
    expect(mergeLists([], ['a'], ['b']), ['a', 'b']);
    expect(mergeData('roll', base: {'used': 100}, mine: {'used': 150}, theirs: {'used': 130}), {
      'used': 180.0,
    });
  });
}
