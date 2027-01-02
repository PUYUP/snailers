import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color, Offset, Size;
import 'package:snailog_api/api_v1.dart' show JournalClient;
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/journal_stock.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart';
import 'package:snailog_core/src/features/canvas/recall.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/canvas/used.dart';

import 'support/journal_server.dart';

/// Pages that come back on a day: when that is, what the phone rings for, and that they're kept.
void main() {
  Recall one(String page, DateTime day, {bool yearly = false, String id = 'r', DateTime? seen}) =>
      Recall(id: id, page: page, day: day, yearly: yearly, seen: seen);

  group('when', () {
    test('months ahead end on the last day of a shorter one', () {
      expect(monthsAfter(DateTime(2027, 1, 2), 12), DateTime(2028, 1, 2));
      expect(monthsAfter(DateTime(2027, 1, 31), 1), DateTime(2027, 2, 28));
      expect(monthsAfter(DateTime(2027, 8, 31), 6), DateTime(2028, 2, 29));
      expect(monthsAfter(DateTime(2027, 12, 15), 1), DateTime(2028, 1, 15));
    });

    test('it comes once, and waits until something is done about it', () {
      final it = one('p', DateTime(2028, 1, 2));
      final (before, after) = (DateTime(2028, 1, 2, 18, 59), DateTime(2028, 1, 2, 19, 1));
      expect((it.nextAfter(before), it.lastBefore(before)), (it.day, null));
      expect(it.waiting(before), isNull);
      expect((it.nextAfter(after), it.waiting(after)), (null, it.day));
      expect(it.waiting(DateTime(2029)), it.day);
      expect(it.but(seen: () => it.day).waiting(after), isNull);
    });

    test('every year, and a day there isn’t in most of them', () {
      final it = one('p', DateTime(2028, 2, 29), yearly: true);
      final later = DateTime(2028, 6);
      expect((it.lastBefore(later), it.nextAfter(later)), (it.day, DateTime(2029, 2, 28)));
      expect(it.nextAfter(DateTime(2031, 12)), DateTime(2032, 2, 29));
      // Dealt with this year, it waits again in the next.
      final done = it.but(seen: () => it.day);
      expect(done.waiting(later), isNull);
      expect(done.waiting(DateTime(2029, 3)), DateTime(2029, 2, 28));
      // On the day itself, before its hour.
      expect(it.nextAfter(DateTime(2029, 2, 28, 12)), DateTime(2029, 2, 28));
      expect(it.lastBefore(DateTime(2029, 2, 28, 12)), DateTime(2028, 2, 29));
    });

    test('how long ago that was', () {
      String? ago(DateTime then, [DateTime? day]) => agoOn(day ?? DateTime(2028, 1, 2), then);
      expect(ago(DateTime(2027, 1, 2)), 'A year ago');
      expect(ago(DateTime(2027, 1, 3)), '11 months ago');
      expect(ago(DateTime(2025, 1, 2)), '3 years ago');
      expect(ago(DateTime(2027, 12, 2)), 'A month ago');
      expect(ago(DateTime(2027, 12, 3)), '30 days ago');
      expect(ago(DateTime(2028)), 'Yesterday');
      expect(ago(DateTime(2028, 1, 2)), isNull);
      expect(ago(DateTime(2028, 5)), isNull);
      expect(ago(DateTime(2028, 2, 29), DateTime(2029, 2, 28)), 'A year ago');
      expect(ago(DateTime(2027, 1, 31), DateTime(2027, 2, 28)), 'A month ago');
    });

    test('how far ahead it is: this year’s day and next year’s don’t look the same', () {
      final now = DateTime(2027, 1, 2, 11, 46, 30);
      String far(DateTime at) => farOff(now, at);
      expect(far(DateTime(2027, 1, 2, 11, 47)), 'In a minute');
      expect(far(DateTime(2027, 1, 2, 11, 50)), 'In 4 minutes');
      expect(far(DateTime(2027, 1, 2, 12, 45)), 'In 59 minutes');
      expect(far(DateTime(2027, 1, 2, 12, 50)), 'In an hour');
      expect(far(DateTime(2027, 1, 2, 19)), 'In 7 hours');
      expect(far(DateTime(2027, 1, 3, 0, 5)), 'Tomorrow');
      expect(far(DateTime(2027, 1, 14, 9)), 'In 12 days');
      expect(far(DateTime(2027, 2, 1, 9)), 'In 30 days');
      expect(far(DateTime(2027, 2, 2, 9)), 'In a month');
      expect(far(DateTime(2027, 12, 31, 9)), 'In 11 months');
      expect(far(DateTime(2028, 1, 2, 11, 50)), 'In a year');
      expect(far(DateTime(2030, 1, 2, 11, 50)), 'In 3 years');
      // The last day of a shorter month is a month on.
      expect(farOff(DateTime(2027, 1, 31, 9), DateTime(2027, 2, 28, 9)), 'In a month');
    });

    test('written down and read again it’s the same', () {
      final all = Recall(
        id: 'r',
        page: 'p',
        day: DateTime(2028, 1, 2),
        at: 450,
        things: const ['a', 'b'],
        yearly: true,
        words: 'Halo!',
        since: DateTime(2027, 1, 2),
        seen: DateTime(2028, 1, 2),
      );
      expect(Recall.fromJson('r', all.toJson()), all);
      expect(Recall.fromJson('r', one('p', DateTime(2028)).toJson()), one('p', DateTime(2028)));
      expect(RecallLook.of(RecallLook.ticket.on(DateTime(2028, 1, 2))), (
        RecallLook.ticket,
        DateTime(2028, 1, 2),
      ));
      expect(RecallLook.of(RecallLook.bell.on(DateTime(2028))), (RecallLook.bell, null));
      expect(RecallLook.of('recall/something newer'), isNull);
      expect(RecallLook.of(allStickers.first), isNull);
    });
  });

  group('on the shelf', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('recall'));
    tearDown(() => root.deleteSync(recursive: true));

    final now = DateTime(2027, 1, 2, 12);
    Sticker sticker(String id) => Sticker(
      id: id,
      picture: allStickers.first,
      pose: const Pose(Offset(40, 90)),
      size: const Size(20, 20),
    );

    Future<Shelf> shelfWith(int pages, {String at = 'one'}) async {
      final shelf = await Shelf.open(Directory('${root.path}/$at'));
      await shelf.addBook(
        Book(
          id: 'b',
          name: 'Trips',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF5C8F62)),
          pages: [for (var i = 0; i < pages; i++) 'p$i'],
        ),
      );
      for (var i = 0; i < pages; i++) {
        await shelf.write('p$i', Leaf(things: [sticker('s$i')]));
        await shelf.label('p$i', name: i == 1 ? 'At the sea' : '', day: DateTime(2027, 1, 2));
      }
      return shelf;
    }

    test('set, changed, taken off, and each of them undone', () async {
      final shelf = await shelfWith(2);
      final first = one('p0', DateTime(2028, 1, 2));
      final undo = await shelf.recall(first);
      Future<Shelf> again() => Shelf.open(Directory('${root.path}/one'));
      expect((await again()).recalls, {'r': first});
      final back = await shelf.recall(first.but(words: 'Halo'));
      expect((await again()).recalls['r']!.words, 'Halo');
      await back();
      expect((await again()).recalls, {'r': first});
      final there = await shelf.forgetRecall('r');
      expect((await again()).recalls, isEmpty);
      await there();
      expect(shelf.recalls, {'r': first});
      await undo();
      expect((await again()).recalls, isEmpty);
    });

    test('in the bin it doesn’t ring, and it’s gone with the page', () async {
      final shelf = await shelfWith(3);
      await shelf.recall(one('p0', DateTime(2028, 1, 2)));
      expect(ringsOf(shelf, now), hasLength(1));
      final undo = await shelf.throwPages(['p0']);
      expect(ringsOf(shelf, now), isEmpty);
      expect(shelf.recalls, hasLength(1), reason: 'put back, it comes again');
      await undo();
      expect(ringsOf(shelf, now), hasLength(1));
      await shelf.throwPages(['p0']);
      await shelf.burn([...shelf.bin]);
      expect(shelf.recalls, isEmpty);
    });

    test('on the list of what was used it’s one thing, whatever its day', () {
      Thing dated(String id, DateTime day) => Sticker(
        id: id,
        picture: RecallLook.ticket.on(day),
        pose: const Pose(Offset(40, 90)),
        size: const Size(20, 20),
      );
      final used = usedOn(Leaf(things: [dated('a', DateTime(2028)), dated('b', DateTime(2029))]));
      final one = used.singleWhere((one) => one.kind == UsedKind.sticker);
      expect((one.id, one.amount), ('recall/ticket', 2));
      expect(usedName(one.kind, one.id), 'Ticket');
    });

    test('a copy of a page doesn’t come back', () async {
      final shelf = await shelfWith(2);
      await shelf.recall(one('p0', DateTime(2028, 1, 2)));
      await shelf.copyPages(['p0'], shelf.bookById('b')!, 1);
      expect(shelf.bookById('b')!.pages, hasLength(3));
      expect(shelf.recalls.values.map((one) => one.page), ['p0']);
      expect(shelf.chainOf('p0'), ['p0']);
    });

    test('what the phone rings for', () async {
      final shelf = await shelfWith(3);
      await shelf.recall(one('p0', DateTime(2028, 1, 2)));
      await shelf.recall(one('p1', DateTime(2027, 7, 2), yearly: true, id: 'y'));
      await shelf.recall(
        one('p2', DateTime(2027, 2, 2), id: 'w').but(words: 'Did you go?', at: 8 * 60),
      );
      await shelf.recall(one('p2', DateTime(2026, 2, 2), id: 'over'));
      expect(
        [for (final ring in ringsOf(shelf, now)) (ring.title, ring.at, ring.body, ring.page)],
        [
          ('A month ago on this page', DateTime(2027, 2, 2, 8), 'Did you go?', 'back/w'),
          ('6 months ago on this page', DateTime(2027, 7, 2, 19), 'At the sea', 'back/y'),
          ('A year ago on this page', DateTime(2028, 1, 2, 19), 'Tap to see it again.', 'back/r'),
          // Someone may not open the app for a year.
          ('A year ago on this page', DateTime(2028, 7, 2, 19), 'At the sea', 'back/y'),
        ],
      );
      expect(ringsOf(shelf, now).map((ring) => ring.id).toSet(), hasLength(4));
      // With hundreds the next ones are told to the phone.
      for (var i = 0; i < 300; i++) {
        shelf.recalls['m$i'] = one('p0', DateTime(2027, 1, 3 + i), id: 'm$i');
      }
      final rings = ringsOf(shelf, now, most: 120);
      expect(rings, hasLength(40));
      expect(rings.first.at, DateTime(2027, 1, 3, 19));
      expect(rings.last.at, DateTime(2027, 2, 10, 19));
    });

    test('an answer is tied to it, like it or not', () async {
      final shelf = await shelfWith(1);
      await shelf.write(
        'p0',
        Leaf(
          paper: const Paper(color: Color(0xFFFFEEDD)),
          things: [
            Tape(
              id: 't',
              roll: allRolls.first.id,
              width: 15,
              seed: 3,
              line: const [Offset(10, 20), Offset(60, 20)],
            ),
            const Photo(
              id: 'f',
              picture: 'photo_x',
              pose: Pose(Offset(70, 80)),
              size: Size(60, 40),
            ),
            sticker('s'),
            const Words(
              id: 'w',
              text: 'Hujan',
              style: WordStyle(),
              pose: Pose(Offset(70, 150)),
              size: Size(60, 20),
            ),
          ],
        ),
      );
      final alike = await shelf.answer('p0', alike: true, pro: false);
      expect(alike.short, isFalse);
      final leaf = await shelf.read(alike.page);
      expect(leaf.paper.color, const Color(0xFFFFEEDD));
      expect(leaf.things.map((thing) => thing.runtimeType), [Tape, Frame]);
      expect((leaf.things.last as Frame).size, const Size(60, 40));
      expect({for (final thing in leaf.things) thing.id}.intersection({'t', 'f'}), isEmpty);
      final plain = await shelf.answer(alike.page, alike: false, pro: false);
      expect((await shelf.read(plain.page)).things, isEmpty);
      // At the end, and a blank one stays the last if there is one.
      expect(shelf.bookById('b')!.pages.take(3), ['p0', alike.page, plain.page]);
      await shelf.label(alike.page, name: '', day: DateTime(2028, 1, 2));
      await shelf.label(plain.page, name: 'Later', day: DateTime(2029, 1, 2));
      for (final page in ['p0', alike.page, plain.page]) {
        expect(shelf.chainOf(page), ['p0', alike.page, plain.page]);
      }
      expect(shelf.answeredBy(plain.page), alike.page);
      // With the one between them in the bin the others still belong together.
      await shelf.throwPages([alike.page]);
      expect(shelf.chainOf('p0'), ['p0', plain.page]);
      expect(shelf.chainOf(plain.page), ['p0', plain.page]);
      await shelf.burn([...shelf.bin]);
      expect(shelf.chainOf(plain.page), ['p0', plain.page], reason: 'gone for good as well');
      final again = await Shelf.open(Directory('${root.path}/one'));
      expect(again.answeredBy(plain.page), 'p0');
      expect(again.nameOf(plain.page), 'Later');
    });

    test('a roll that’s nearly finished isn’t stretched for an answer', () async {
      final shelf = await shelfWith(1);
      final roll = allRolls.firstWhere(
        (roll) => shelf.left(roll.id, open: const {}, pro: false) < 1e6,
      );
      Tape tape(String id, double length) => Tape(
        id: id,
        roll: roll.id,
        width: 15,
        seed: 3,
        line: [const Offset(0, 20), Offset(length, 20)],
      );
      final all = shelf.left(roll.id, open: const {}, pro: false);
      await shelf.write('p0', Leaf(things: [tape('a', all * 0.6), tape('b', all * 0.1)]));
      final made = await shelf.answer('p0', alike: true, pro: false);
      expect(made.short, isTrue);
      expect((await shelf.read(made.page)).things.single, isA<Tape>());
      final pro = await shelf.answer('p0', alike: true, pro: true);
      expect(pro.short, isFalse);
      expect((await shelf.read(pro.page)).things, hasLength(2));
    });

    test('a journal on paper comes back as well, under its own name', () async {
      final shelf = await shelfWith(1);
      final page = OnPaper.page('i1');
      expect((OnPaper.item(page), OnPaper.item('p0')), ('i1', null));
      shelf.callPaper('i1', name: 'Rain in Bandung', day: DateTime(2026, 1, 2, 15, 30));
      final off = await shelf.recall(one(page, DateTime(2028, 1, 2)));
      final ring = ringsOf(shelf, now).single;
      expect(
        (ring.title, ring.body, ring.at),
        ('2 years ago on this page', 'Rain in Bandung', DateTime(2028, 1, 2, 19)),
      );
      expect(ring.picture, endsWith('back_made-i1.png'));
      // It isn't one of the pages that are counted.
      final stock = JournalStock.of(shelf, {'label $page', 'recall r'});
      expect((stock.here[JournalPart.pages], stock.waiting[JournalPart.pages]), (1, null));

      await shelf.renamePaper('i1', 'Rain');
      await shelf.renamePaper('i2', 'Never asked to come back');
      expect((shelf.nameOf(page), shelf.labels.length), ('Rain', 2));
      // Undone or called off, its name isn't needed here either; back again it is.
      final back = await shelf.forgetRecall('r');
      expect((shelf.labels.length, ringsOf(shelf, now).length), (1, 0));
      await back();
      expect((shelf.nameOf(page), shelf.recalls.length), ('Rain', 1));
      await off();
      expect((shelf.labels.length, shelf.recalls.length), (1, 0));
    });

    test('its answer is tied to it, on another phone too', () async {
      final server = PretendServer();
      Future<bool> sync(Shelf shelf) => JournalKeeper(shelf, server.client, server.dio).run();
      final shelf = await shelfWith(1);
      final [first, second, third] = [
        for (final id in ['i1', 'i2', 'i3']) OnPaper.page(id),
      ];
      final came = DateTime.now().subtract(const Duration(days: 2));
      final day = DateTime(came.year, came.month, came.day);
      shelf.callPaper('i1', name: 'n' * 180, day: DateTime(2025));
      await shelf.recall(one(first, day));
      await shelf.recall(one(first, DateTime(day.year + 3), id: 'later'));
      for (var times = 0; times < 2; times++) {
        await shelf.answerOnPaper('i1', 'i2', name: 'Two', day: DateTime(2026));
      }
      await shelf.answerOnPaper('i2', 'i3', name: 'Three', day: DateTime(2027));
      expect(shelf.nameOf(first), hasLength(100));
      expect((shelf.recalls['r']!.seen, shelf.recalls['later']!.seen), (day, null));
      expect(shelf.chainOf(second), [first, second, third]);
      // What's tied to another stays so, also when nothing brings it back any more.
      await shelf.forgetRecall('r');
      await shelf.forgetRecall('later');
      expect(shelf.chainOf(third), [first, second, third]);
      expect(await sync(shelf), isTrue);
      final other = await Shelf.open(Directory('${root.path}/two'));
      expect(await sync(other), isTrue);
      expect(other.chainOf(first), [first, second, third]);
      expect((other.nameOf(second), other.dayOf(second)), ('Two', DateTime(2026)));
    });

    test('on the next phone too, and off it again', () async {
      final server = PretendServer();
      final JournalClient client = server.client;
      final Dio storage = server.dio;
      Future<bool> sync(Shelf shelf) => JournalKeeper(shelf, client, storage).run();
      final first = await shelfWith(2);
      final it = one(
        'p0',
        DateTime(2028, 1, 2),
        yearly: true,
      ).but(words: 'Halo', things: ['s0'], since: DateTime(2027, 1, 2));
      await first.recall(it);
      final answer = (await first.answer('p0', alike: false, pro: false)).page;
      expect(await sync(first), isTrue);
      final second = await Shelf.open(Directory('${root.path}/two'));
      expect(await sync(second), isTrue);
      expect(second.recalls, {'r': it});
      expect(second.chainOf(answer), ['p0', answer]);
      expect(ringsOf(second, now), hasLength(2));
      await second.recall(it.but(seen: () => DateTime(2028, 1, 2)));
      expect(await sync(second), isTrue);
      expect(await sync(first), isTrue);
      expect(first.recalls['r']!.seen, DateTime(2028, 1, 2));
      await first.forgetRecall('r');
      expect(await sync(first), isTrue);
      expect(await sync(second), isTrue);
      expect(second.recalls, isEmpty);
    });
  });
}
