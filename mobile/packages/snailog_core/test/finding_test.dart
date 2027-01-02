import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color, Offset, Size;
import 'package:snailog_api/api_v1.dart' show VisibilityEnum;
import 'package:snailog_core/src/features/canvas/finding.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/i18n/tr.dart';

/// Pages are found by what's written on them, their name, their day and hashtags.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Shelf shelf;
  late Finding finding;

  Leaf said(String text) => Leaf(
    things: [
      Words(
        id: 'w',
        text: text,
        style: const WordStyle(),
        pose: const Pose(Offset(70, 70)),
        size: const Size(60, 20),
      ),
      Sticker(
        id: 's',
        picture: allStickers.first,
        pose: const Pose(Offset(70, 120)),
        size: const Size(20, 20),
      ),
    ],
  );

  Book journal(String id, List<String> pages) => Book(
    id: id,
    name: id,
    size: BookSize.a5,
    cover: const Cover(color: Color(0xFF445566)),
    pages: pages,
  );

  setUp(() async {
    root = Directory.systemTemp.createTempSync('finding');
    shelf = await Shelf.open(root);
    await shelf.addBook(journal('Trips', ['a', 'b', 'c', 'empty']));
    await shelf.addBook(journal('Food', ['d']));
    await shelf.write('a', said('Pagi di Café Laut\nhujan turun pelan'));
    await shelf.write('b', said('Rainy morning, tea with 2 sugars'));
    await shelf.write('c', const Leaf());
    await shelf.write('d', said('Nasi goreng ${'enak sekali ' * 20} buatan ibu'));
    await shelf.label('a', name: 'At the sea', day: DateTime(2026, 12, 28));
    await shelf.label('b', name: '', day: DateTime(2026, 11, 2));
    await shelf.label('c', name: 'To do', day: DateTime(2026, 11, 2));
    await shelf.label('d', name: '', day: DateTime(2025, 12, 5));
    finding = Finding(shelf);
    await finding.look();
  });
  tearDown(() {
    appLanguage = AppLanguage.english;
    finding.dispose();
    root.deleteSync(recursive: true);
  });

  List<String> pages(String wanted, {Book? book, (int, int)? month}) => [
    for (final one in finding.find(wanted, book: book, month: month)) one.page,
  ];

  test('by the words on it, however they’re written', () {
    expect(pages('cafe laut'), ['a']);
    expect(pages('HUJAN'), ['a']);
    expect(pages('sea'), ['a'], reason: 'its name');
    expect(pages('hujan tea'), isEmpty, reason: 'on two pages');
    final one = finding.find('laut').single;
    expect((one.number, one.book.name), (1, 'Trips'));
    expect(one.said, 'Pagi di Café Laut');
    expect(one.said.substring(one.at.single.$1, one.at.single.$2), 'Laut');
    // Far on in a long line: from there.
    final far = finding.find('ibu').single;
    expect(far.said, startsWith('…'));
    expect(far.said.length, lessThan(60));
    expect(far.said.substring(far.at.single.$1, far.at.single.$2), 'ibu');
  });

  test('by its day, in the language of the app', () {
    expect(pages('28 december'), ['a']);
    expect(pages('december'), ['a', 'd']);
    expect(pages('dec 2025'), ['d']);
    expect(pages('2026'), ['a', 'c', 'b']);
    // Its number, a number written on it; not the beginning of a year.
    expect(pages('2'), ['c', 'b']);
    expect(pages('20'), isEmpty);
    appLanguage = AppLanguage.indonesian;
    expect(pages('28 des'), ['a']);
    expect(pages('desember 2025'), ['d']);
    appLanguage = AppLanguage.japanese;
    expect(pages('12月28日'), ['a']);
  });

  test('by hashtags of what’s on it, and of its post', () async {
    await shelf.retag(allStickers.first, ['cat']);
    expect(pages('#cat'), ['a', 'b', 'd']);
    expect(finding.find('#ca').first.said, '#cat');
    await shelf.post(
      'b',
      const Post(sight: VisibilityEnum.public, words: 'So cosy', tags: ['tea']),
    );
    expect(pages('#tea'), ['b']);
    expect(pages('cosy'), ['b']);
    expect(pages('#rainy'), isEmpty, reason: 'not a hashtag');
  });

  test('in one journal, and by the month', () {
    expect(pages('', book: shelf.bookById('Trips')), ['a', 'c', 'b']);
    expect(pages('', month: (2026, 11)), ['c', 'b']);
    // Without the empty one at the end.
    final months = finding.months();
    expect(
      [for (final one in months) (one.year, one.month, one.pages.length)],
      [(2026, 12, 1), (2026, 11, 2), (2025, 12, 1)],
    );
  });

  test('what was changed is read again, the rest is remembered', () async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await shelf.write('b', said('A new day'));
    await shelf.throwPages(['a']);
    final next = Finding(shelf);
    await next.look();
    expect(next.find('rainy'), isEmpty);
    expect(next.find('new day').single.page, 'b');
    expect(next.find('goreng').single.page, 'd');
    expect(next.find('laut'), isEmpty, reason: 'in the bin');
    expect(shelf.wordsFile.readAsStringSync(), isNot(contains('Laut')));
    next.dispose();
  });

  test('hundreds of pages are searched at once', () async {
    final book = shelf.bookById('Food')!;
    await shelf.insert([for (var i = 0; i < 400; i++) said('Entry $i of many ${'word ' * 40}')]);
    expect(book.pages, hasLength(401));
    await finding.look();
    final watch = Stopwatch()..start();
    expect(finding.find('entry 399').single.said, startsWith('Entry 399'));
    expect(watch.elapsedMilliseconds, lessThan(400));
  });
}
