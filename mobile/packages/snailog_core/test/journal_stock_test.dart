import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snailog_api/api_v1.dart' show SnailogApiV1;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/journal_stock.dart';
import 'package:snailog_core/src/features/canvas/journal_sync.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/home/home_order.dart';

import 'support/journal_server.dart';

/// What the app says of the digital journals without a connection: how much there is, and what
/// only this phone has so far.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late PretendServer server;

  setUp(() {
    root = Directory.systemTemp.createTempSync('stock');
    server = PretendServer();
  });
  tearDown(() => root.deleteSync(recursive: true));

  Uint8List png() => img.encodePng(img.Image(width: 40, height: 50, numChannels: 4));
  Leaf leaf(String text) => Leaf(
    things: [
      Words(
        id: 'w',
        text: text,
        style: const WordStyle(),
        pose: const Pose(Offset(70, 50)),
        size: const Size(60, 20),
      ),
    ],
  );

  test('what was made, changed or thrown away here, until the server has it', () async {
    final shelf = await Shelf.open(Directory('${root.path}/one'));
    JournalKeeper keeper() => JournalKeeper(shelf, server.client, server.dio);
    Future<JournalStock> stock() async => JournalStock.of(shelf, await keeper().unsent());

    // The book that's there to begin with doesn't count until something is done with it.
    var now = await stock();
    expect((now.isNothing, now.isSaved, now.left), (true, true, 0));

    final cat = await shelf.addSticker(png(), 1.2);
    final post = await shelf.addSticker(png(), 1.3, postage: true);
    await shelf.retag(post.id, ['japan']);
    await shelf.addStamp(png());
    final page = shelf.current.pages.single;
    await shelf.write(page, leaf('Halo'));
    now = await stock();
    expect(now.here, {
      JournalPart.books: 1,
      JournalPart.pages: 1,
      JournalPart.stickers: 1,
      JournalPart.postage: 1,
      JournalPart.stamps: 1,
      JournalPart.papers: 0,
      JournalPart.washi: 0,
      JournalPart.layouts: 0,
      JournalPart.colours: 0,
    });
    // A stamp and its hashtags are one thing.
    expect(now.waiting, {
      JournalPart.books: 1,
      JournalPart.pages: 1,
      JournalPart.stickers: 1,
      JournalPart.postage: 1,
      JournalPart.stamps: 1,
    });
    expect((now.left, now.isSaved, now.isNothing), (5, false, false));

    // All but one picture gets there.
    server.sour[post.id] = 500;
    expect(await keeper().run(), isFalse);
    now = await stock();
    expect(now.waiting, {JournalPart.postage: 1});
    server.sour.clear();
    expect(await keeper().run(), isTrue);
    now = await stock();
    expect((now.left, now.isSaved, now.isNothing), (0, true, false));

    // Without a connection: another word on the page, something stuck on the cover, one sticker
    // less, and a colour of one's own.
    server.offline = true;
    await shelf.write(page, leaf('Halo lagi'));
    await shelf.write(shelf.current.front, leaf('2026'));
    await shelf.dropSticker(cat);
    now = await stock();
    expect(now.here[JournalPart.stickers], 0);
    expect(now.waiting[JournalPart.pages], 1);
    expect(now.waiting[JournalPart.books], 1);
    expect(now.waiting[JournalPart.stickers], 1);
    server.offline = false;
    expect(await keeper().run(), isTrue);
    expect((await stock()).isSaved, isTrue);

    // Another phone got all of it from there: nothing of it is only on that one.
    final other = await Shelf.open(Directory('${root.path}/two'));
    final its = JournalKeeper(other, server.client, server.dio);
    expect(await its.run(), isTrue);
    now = JournalStock.of(other, await its.unsent());
    expect((now.here[JournalPart.postage], now.here[JournalPart.pages]), (1, 1));
    expect(now.isSaved, isTrue);
  });

  test('something without a count of its own is something all the same', () {
    const stock = JournalStock(here: {JournalPart.pages: 3}, isSaved: false);
    expect(stock.left, 1);
    expect(const JournalStock(here: {JournalPart.pages: 3}).left, 0);
  });

  test('it’s counted by itself, with and without a connection', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
    Shelf.account = () async => '7';
    addTearDown(() => Shelf.account = null);
    final app = ProviderContainer(
      retry: neverByItself,
      overrides: [
        hasDigitalProvider.overrideWithValue(true),
        snailogApiProvider.overrideWithValue(SnailogApiV1(server.dio)),
        journalStorageProvider.overrideWithValue(server.dio),
      ],
    );
    addTearDown(app.dispose);
    final sync = app.read(journalSyncProvider.notifier);
    JournalStock stock() => app.read(journalStockProvider)!;
    // As soon as what was begun for it is done.
    Future<void> counted() => Future<void>.delayed(const Duration(milliseconds: 50));

    expect(app.read(journalStockProvider), isNull);
    await sync.start();
    await counted();
    expect(app.read(journalSyncProvider), JournalKept.saved);
    expect(stock().isNothing, isTrue);

    server.offline = true;
    final shelf = await Shelf.open();
    await shelf.addSticker(png(), 1.3, postage: true);
    await sync.now();
    await counted();
    expect(app.read(journalSyncProvider), JournalKept.waiting);
    expect(stock().here[JournalPart.postage], 1);
    expect(stock().waiting, {JournalPart.postage: 1});

    server.offline = false;
    await sync.now();
    await counted();
    expect(app.read(journalSyncProvider), JournalKept.saved);
    expect((stock().here[JournalPart.postage], stock().left), (1, 0));

    // Signed out: it's nobody's any more.
    sync.stop();
    expect(app.read(journalStockProvider), isNull);
  });
}
