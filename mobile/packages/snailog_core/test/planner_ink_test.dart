import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/hand.dart';
import 'package:snailog_core/src/features/canvas/hand_pad.dart';
import 'package:snailog_core/src/features/canvas/hand_reader.dart';
import 'package:snailog_core/src/features/canvas/hand_sheet.dart';
import 'package:snailog_core/src/features/canvas/plan_page.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/handwriting.dart';
import 'support/shots.dart';

/// Reads what it was told that it says.
class _Reader extends HandReader {
  HandModel _here = HandModel.here;
  List<String> says = const [];
  int reads = 0;
  bool? fetchedNow;

  @override
  HandModel? get model => _here;
  @override
  Future<HandModel> look() async => _here;
  @override
  Future<bool> fetch({bool now = false}) async {
    fetchedNow = now;
    if (!now) return false;
    _here = HandModel.here;
    notifyListeners();
    return true;
  }

  @override
  Future<List<String>> read(List<Stroke> row, {String before = ''}) async {
    if (_here != HandModel.here || !row.any(HandReader.isRead)) return const [];
    reads++;
    return says;
  }
}

class _Bell extends PlanBell {
  List<PlanRing> rings = const [];
  @override
  Future<void> open(ValueChanged<String> onTap) async {}
  @override
  Future<void> set(List<PlanRing> rings, {bool signedOut = false}) async => this.rings = rings;
  @override
  Future<bool> ask() async => true;
  @override
  Future<bool> isExact() async => true;
}

/// Writing in a planner with a finger or a pen: on the page itself, or with a phone in hand on a
/// sheet below it.
void main() {
  setUpAll(() => loadLetters(always: true));
  final day = DateTime(2027, 1, 6);
  late Directory folder;
  late Shelf shelf;
  late _Reader reader;
  late _Bell bell;
  setUp(() {
    PenCase.startsByHand = true;
    folder = Directory.systemTemp.createTempSync('inking');
    reader = _Reader();
    bell = _Bell();
  });
  tearDown(() async {
    PenCase.startsByHand = false;
    appLanguage = AppLanguage.english;
    for (var i = 0; folder.existsSync(); i++) {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        if (i == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Future<void> settle(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> becomes(WidgetTester tester, Object? Function() what, Object? wanted) async {
    final fits = wrapMatcher(wanted);
    for (var i = 0; i < 300 && !fits.matches(what(), {}); i++) {
      await settle(tester, 1);
    }
    expect(what(), wanted);
    await settle(tester, 2);
  }

  Future<void> begin(
    WidgetTester tester, {
    Size size = const Size(360, 800),
    PlanEach each = PlanEach.day,
    List<PlanEntry> entries = const [],
    PlanLook look = const PlanLook(),
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      await shelf.addPlanner(
        Book(
          id: 'b1',
          name: 'Harianku',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF84492A)),
          pages: [planPage('b1', each.startOf(day))],
        ),
        look.but(each: each),
        day,
      );
      for (final one in entries) {
        await shelf.putEntry(one);
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hasEverythingProvider.overrideWithValue(false),
          planBellProvider.overrideWithValue(bell),
          handReaderProvider.overrideWithValue(reader),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          locale: Locale(appLanguage == AppLanguage.indonesian ? 'id' : 'en'),
          supportedLocales: const [Locale('en'), Locale('id')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: PlannerPage('b1', day: day),
        ),
      ),
    );
    await settle(tester);
    for (var i = 0; i < 300 && find.byType(CustomPaint).evaluate().length < 3; i++) {
      await settle(tester, 1);
    }
    await settle(tester, 3);
  }

  PlanEntry one(PlanKind kind, int at, String text, {Hand? hand, DateTime? on, int? remind}) =>
      PlanEntry(
        id: '${kind.name}$at${on?.day ?? ''}',
        planner: 'b1',
        day: on ?? day,
        kind: kind,
        text: text,
        begins: kind == PlanKind.plan ? at : null,
        place: kind == PlanKind.plan ? null : at,
        remind: remind,
        hand: hand,
      );

  Finder ink() =>
      find.byWidgetPredicate((one) => one is CustomPaint && one.painter is HandPadPainter);
  HandPadPainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(ink()).painter! as HandPadPainter;

  /// A point of the page on the screen; and of the line that's written on.
  Offset onPage(WidgetTester tester, Offset page) =>
      tester.renderObject<RenderBox>(ink()).localToGlobal(page * painter(tester).dot);

  /// The sheet of a phone, and a point of it: that's so far below the top of what's on it.
  Finder sheet() =>
      find.byWidgetPredicate((one) => one is CustomPaint && one.painter is HandSheetPainter);
  HandSheetPainter paper(WidgetTester tester) =>
      tester.widget<CustomPaint>(sheet()).painter! as HandSheetPainter;
  HandPad pad(WidgetTester tester) => paper(tester).pad;
  Offset onSheet(WidgetTester tester, Offset at, {double down = 0}) {
    final HandSheetPainter(:dot, :inset, :top) = paper(tester);
    return tester
        .renderObject<RenderBox>(sheet())
        .localToGlobal(Offset(at.dx * dot + inset, (at.dy + down - top.value) * dot));
  }

  /// What's on the page of the line that's open.
  Words? seen(WidgetTester tester) => [
    for (final one in tester.widgetList<CustomPaint>(find.byType(CustomPaint)))
      if (one.painter case final WrittenPainter painter) painter.words,
  ].firstOrNull;

  var pointer = 50;

  /// Draws [strokes] with a finger or a pen; [at] says where each of their points is.
  Future<void> draw(
    WidgetTester tester,
    List<Stroke> strokes,
    Offset Function(Offset) at, {
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) async {
    for (final stroke in strokes) {
      final points = Hand.full(stroke).points;
      final finger = await tester.startGesture(at(points.first), kind: kind, pointer: ++pointer);
      for (final (index, point) in points.indexed) {
        await finger.moveTo(at(point), timeStamp: Duration(milliseconds: 8 * index));
      }
      await finger.up();
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> write(
    WidgetTester tester,
    String text, {
    double from = 1,
    int row = 0,
    double? down,
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) => draw(
    tester,
    writtenRow(text),
    (point) => onSheet(tester, point + Offset(from, 0), down: down ?? row * Hand.high),
    kind: kind,
  );

  /// Until it's on the screen: what's kept is there at once, what's told of it a moment later.
  Future<void> until(WidgetTester tester, Finder what) =>
      becomes(tester, () => what.evaluate().length, 1);

  Finder said(Pattern what) => find.bySemanticsLabel(what);
  Future<void> press(WidgetTester tester, Pattern what) async {
    for (var i = 0; i < 300 && said(what).evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    await tester.ensureVisible(said(what).first);
    await tester.pump();
    await tester.tapAt(tester.getCenter(said(what).first));
    await settle(tester);
  }

  DayPlan plan([DateTime? on]) => shelf.plans.on('b1', on ?? day);

  testWidgets('a line by finger: on a sheet that stays, and one line on the page', (tester) async {
    appLanguage = AppLanguage.indonesian;
    await begin(tester, entries: [one(PlanKind.task, 0, 'Siram bonsai')]);
    await shot(tester, 'ink1');
    await press(tester, 'Tugas, Tulis di sini');
    // Three rows that are high enough for a finger, and the keyboard stays away.
    final HandSheetPainter(:dot, :top) = paper(tester);
    expect(Hand.high * dot, closeTo(74, 1));
    expect(tester.getSize(sheet()), const Size(340, 222));
    expect(pad(tester).spot!.slot, 'plan.task.1');
    expect(tester.testTextInput.isVisible, isFalse);
    await shot(tester, 'ink2');
    reader.says = ['Beli pakan siput', 'Beli pakan siplit'];
    await write(tester, 'Beli pakan');
    await shot(tester, 'ink3');
    final corner = tester.getTopLeft(sheet());
    final first = seen(tester)!;
    await tester.pump(const Duration(milliseconds: 460));
    await settle(tester, 3);
    // On to the row below it: nothing has moved.
    await write(tester, 'siput', row: 1);
    await settle(tester, 6);
    await shot(tester, 'ink4');
    expect(tester.getTopLeft(sheet()), corner);
    expect(top.value, 0);
    // On the page it's one line, and as large as there's room for.
    final whole = seen(tester)!;
    expect(whole.hand!.strokes.length, greaterThan(first.hand!.strokes.length));
    // What was there stays where it is: the line below it is new.
    double topOf(Words one) => one.pose.at.dy - one.size.height / 2;
    expect(topOf(whole), closeTo(topOf(first), 2));
    expect(find.text('Terbaca “Beli pakan siput”'), findsOneWidget);
    await becomes(tester, () => plan().tasks[1]?.text, 'Beli pakan siput');
    final before = plan().tasks[1]!;
    expect(before.hand!.rows.single, hasLength(pad(tester).strokes.length));
    expect(
      before.hand!.width,
      closeTo(
        Hand.widthOf(writtenRow('Beli pakan')) + Hand.widthOf(writtenRow('siput')) + HandSheet.gap,
        5,
      ),
    );
    // On to the next one: the sheet is empty for it.
    await tester.tap(find.byTooltip('Selesai, baris berikutnya'));
    await settle(tester, 6);
    expect(pad(tester).spot!.slot, 'plan.task.2');
    expect(pad(tester).strokes, isEmpty);
    await shot(tester, 'ink5');
    // Away from an empty one: as it was before.
    await tester.tap(find.byTooltip('Selesai, baris berikutnya'));
    await settle(tester, 8);
    expect(sheet(), findsNothing);
    expect(find.text('Tambah tugas'), findsOneWidget);
    await shot(tester, 'ink6');
    expect(plan().tasks[1]!.id, before.id);
    expect(plan().tasks.keys, [0, 1]);
    // Opened again it's on the sheet as it was written, and closing it changes nothing.
    await press(tester, 'Tugas, Beli pakan siput');
    expect(pad(tester).strokes, hasLength(before.hand!.rows.single.length));
    expect(paper(tester).sheet.lastOf(pad(tester).strokes), 1);
    await shot(tester, 'ink13');
    await tester.tap(find.byTooltip('Kembali'));
    await settle(tester, 8);
    expect(plan().tasks[1]!.hand!.mark, before.hand!.mark);
  });

  testWidgets('more than the sheet has rows for: it goes up when the pen rests', (tester) async {
    await begin(tester);
    await press(tester, 'Task, Write here');
    final top = paper(tester).top;
    for (var row = 0; row < 3; row++) {
      await write(tester, 'Beli pakan', row: row);
    }
    // Not while someone is writing.
    expect(top.value, 0);
    await settle(tester, 8);
    expect(top.value, closeTo(2 * Hand.high, 4));
    await write(tester, 'siput', row: 3);
    await settle(tester, 8);
    expect(top.value, closeTo(2 * Hand.high, 4));
    await shot(tester, 'ink14');
    await becomes(
      tester,
      () => plan().tasks[0]?.hand?.rows.single.length,
      writtenRow('Beli pakan').length * 3 + writtenRow('siput').length,
    );
    // Two fingers bring back what's above; what the first one began is no ink.
    final strokes = pad(tester).strokes.length;
    final middle = onSheet(tester, const Offset(20, 2), down: 2 * Hand.high);
    final a = await tester.startGesture(middle, pointer: 901);
    await a.moveBy(const Offset(4, 0));
    final b = await tester.startGesture(middle + const Offset(60, 0), pointer: 902);
    await a.moveBy(const Offset(0, 150));
    await b.moveBy(const Offset(0, 150));
    await a.up();
    await b.up();
    await settle(tester, 4);
    expect(pad(tester).strokes, hasLength(strokes));
    expect(top.value, 0);
  });

  testWidgets('taking back, rubbing out, and the bin', (tester) async {
    await begin(tester);
    await press(tester, 'Task, Write here');
    await write(tester, 'Hill');
    final HandPad(:strokes) = pad(tester);
    final count = strokes.length;
    expect(count, greaterThan(3));
    await tester.tap(find.byTooltip('Undo'));
    await settle(tester, 1);
    expect(pad(tester).strokes, hasLength(count - 1));
    await tester.tap(find.byTooltip('Redo'));
    await settle(tester, 1);
    expect(pad(tester).strokes, hasLength(count));
    // Rubbed out from left to right: nothing is left, and that can be taken back as well.
    await press(tester, 'Erase');
    final finger = await tester.startGesture(onSheet(tester, const Offset(1, 7)));
    for (var x = 1.0; x < 40; x += 0.5) {
      await finger.moveTo(onSheet(tester, Offset(x, 7)));
    }
    await finger.up();
    await settle(tester, 1);
    expect(pad(tester).strokes, isEmpty);
    await tester.tap(find.byTooltip('Undo'));
    await settle(tester, 1);
    expect(pad(tester).strokes, hasLength(count));
    await becomes(tester, () => plan().tasks[0]?.isUnread, true);
    // On the next line it's taken back on the one before.
    await tester.tap(find.byTooltip('Done, next line'));
    await settle(tester, 4);
    expect(pad(tester).spot!.slot, 'plan.task.1');
    await tester.tap(find.byTooltip('Undo'));
    await settle(tester, 1);
    expect(pad(tester).spot!.slot, 'plan.task.0');
    await tester.tap(find.byTooltip('Redo'));
    await settle(tester, 4);
    expect(pad(tester).strokes, hasLength(count));
    // Off the page with it, and back.
    await tester.tap(find.byTooltip('Take this line off'));
    await becomes(tester, () => plan().tasks, isEmpty);
    await until(tester, find.text('Undo'));
    await tester.tap(find.text('Undo'));
    await becomes(tester, () => plan().tasks[0]?.hand?.rows.single.length, count);
  });

  testWidgets('ink in place of letters, letters in place of ink', (tester) async {
    await begin(tester, entries: [one(PlanKind.task, 0, 'order a cake')]);
    // Letters open the keyboard; a pen can take their place.
    await press(tester, 'Task, order a cake');
    expect(find.byKey(const Key('plan-text')), findsOneWidget);
    await press(tester, 'Write by hand');
    expect(find.byKey(const Key('plan-text')), findsNothing);
    expect(find.textContaining('in place of “order a cake”'), findsOneWidget);
    await shot(tester, 'ink7');
    // Nothing was written: it's as it was.
    await tester.tap(find.byTooltip('Back'));
    await settle(tester, 8);
    expect(plan().tasks[0]!.text, 'order a cake');
    await press(tester, 'Task, order a cake');
    await press(tester, 'Write by hand');
    await write(tester, 'Hill');
    await tester.tap(find.byTooltip('Back'));
    await becomes(tester, () => plan().tasks[0]!.hand != null, true);
    await until(tester, find.textContaining('in place of “order a cake”'));
    await shot(tester, 'ink8');
    await tester.tap(find.text('Undo'));
    await becomes(tester, () => plan().tasks[0]!.text, 'order a cake');
    expect(plan().tasks[0]!.hand, isNull);

    // And the other way round: only when something is typed.
    unawaited(shelf.putEntry(one(PlanKind.task, 1, 'hill', hand: written('Hill'))));
    await becomes(tester, () => plan().tasks[1]?.hand != null, true);
    shelf.arrived.value++;
    await settle(tester, 4);
    await press(tester, 'Task, hill');
    await press(tester, 'Type');
    expect(tester.widget<TextField>(find.byKey(const Key('plan-text'))).controller!.text, 'hill');
    await shot(tester, 'ink9');
    await tester.binding.handlePopRoute();
    await settle(tester, 8);
    expect(plan().tasks[1]!.hand, isNotNull);
    await press(tester, 'Task, hill');
    await press(tester, 'Type');
    await tester.enterText(find.byKey(const Key('plan-text')), 'hills');
    await tester.tap(find.byTooltip('Done'));
    await becomes(tester, () => plan().tasks[1]!.hand, isNull);
    expect(plan().tasks[1]!.text, 'hills');
    await until(tester, find.text('Undo'));
    await tester.tap(find.text('Undo'));
    await becomes(tester, () => plan().tasks[1]!.hand, isNotNull);
  });

  testWidgets('what was read wrong is put right, the ink stays', (tester) async {
    appLanguage = AppLanguage.indonesian;
    reader.says = ['Beli pakan siplit', 'Beli pakan siput', 'Beli pakan sipit'];
    await begin(
      tester,
      entries: [
        one(PlanKind.task, 0, '', hand: written('Beli pakan siput')),
        one(PlanKind.plan, 960, '', hand: written('Ambil paket'), remind: 10),
      ],
    );
    // Written on another phone: this one read it.
    await becomes(tester, () => plan().tasks[0]!.text, 'Beli pakan siplit');
    await press(tester, 'Tugas, Beli pakan siplit');
    await settle(tester, 4);
    await tester.tap(find.text('Terbaca “Beli pakan siplit”'));
    await settle(tester, 4);
    await shot(tester, 'ink10');
    await tester.tap(find.text('Beli pakan siput'));
    await tester.tap(find.text('Simpan'));
    await becomes(tester, () => plan().tasks[0]!.text, 'Beli pakan siput');
    expect(plan().tasks[0]!.hand, isNotNull);
    await tester.tap(find.byTooltip('Kembali'));
    await settle(tester, 8);
    expect(plan().tasks[0]!.text, 'Beli pakan siput');
  });

  testWidgets('the reader is fetched once, when someone wants it', (tester) async {
    reader
      .._here = HandModel.missing
      ..says = ['Hill'];
    await begin(tester);
    await press(tester, 'Task, Write here');
    await write(tester, 'Hill');
    await settle(tester, 6);
    expect(reader.fetchedNow, isFalse);
    await tester.tap(find.textContaining('download 20 MB'));
    await settle(tester, 6);
    expect(reader.fetchedNow, isTrue);
    expect(find.text('Read as “Hill”'), findsOneWidget);
    await becomes(tester, () => plan().tasks[0]?.text, 'Hill');
  });

  testWidgets('a note: its rows are those of the page', (tester) async {
    reader.says = ['Hill'];
    await begin(tester);
    await press(tester, 'Notes, Write here');
    // Higher than for one line.
    expect(tester.getSize(sheet()).height, 74 * 4);
    await write(tester, 'Hill');
    await write(tester, 'Till', row: 1);
    await settle(tester, 6);
    expect(pad(tester).spot!.slot, PlanPage.noteId);
    await shot(tester, 'ink11');
    await tester.tap(find.byTooltip('Done'));
    await becomes(tester, () => plan().note?.hand?.rows.length, 2);
    await becomes(tester, () => plan().note!.text, 'Hill\nHill');
    await settle(tester, 6);
    expect(sheet(), findsNothing);
    await shot(tester, 'ink12');
    // Opened again: a row of it goes with the bin, the one that was written on last.
    await press(tester, RegExp('^Notes, Hill'));
    expect(pad(tester).strokes, hasLength(plan().note!.hand!.strokes.length));
    final row = plan().note!.hand!.rows.first.length;
    await write(tester, 'Hill', row: 2);
    await settle(tester, 2);
    await tester.tap(find.byTooltip('Clear this row'));
    await settle(tester, 2);
    await tester.tap(find.byTooltip('Clear this row'));
    await settle(tester, 2);
    expect(pad(tester).strokes, hasLength(row));
    await tester.tap(find.byTooltip('Done'));
    await becomes(tester, () => plan().note?.hand?.rows.length, 1);
  });

  testWidgets('a pen on a phone: the hand that holds it writes nothing', (tester) async {
    const pen = PointerDeviceKind.stylus;
    await begin(tester, size: const Size(412, 915));
    // Along a line of the page it means to write there.
    final at = tester.getCenter(said('Task, Write here').first);
    final begins = await tester.startGesture(at, kind: pen);
    for (var i = 1; i < 12; i++) {
      await begins.moveBy(const Offset(4, 0.3));
    }
    await begins.up();
    await settle(tester, 6);
    final slot = pad(tester).spot!.slot;
    expect(slot, startsWith('plan.task.'));
    await write(tester, 'Hill', kind: pen);
    await settle(tester, 2);
    final count = pad(tester).strokes.length;
    expect(count, writtenRow('Hill').length);
    // A finger doesn't any more, until it's told to.
    await write(tester, 'Hill', row: 1);
    expect(pad(tester).strokes, hasLength(count));
    await shot(tester, 'ink15');
    await press(tester, 'Finger moves the page');
    await write(tester, 'Hill', row: 1);
    expect(pad(tester).strokes, hasLength(count * 2));
    // With that hand on the glass the pen still writes, and the hand leaves nothing.
    final hand = await tester.startGesture(onSheet(tester, const Offset(50, 30)), pointer: 950);
    await write(tester, 'Hill', row: 2, kind: pen);
    await hand.up();
    expect(pad(tester).strokes, hasLength(count * 3));
    // Smaller rows from the next line on.
    await tester.tap(find.byTooltip('Done, next line'));
    await settle(tester, 6);
    expect(Hand.high * paper(tester).dot, closeTo(74, 1));
    await press(tester, 'Finger writes');
    await write(tester, 'Hill', kind: pen);
    await tester.tap(find.byTooltip('Done, next line'));
    await settle(tester, 6);
    expect(Hand.high * paper(tester).dot, closeTo(60, 1));
    await shot(tester, 'ink16');
  });

  testWidgets('a phone that’s turned while someone writes', (tester) async {
    reader.says = ['Beli pakan siput'];
    await begin(tester);
    await press(tester, 'Task, Write here');
    await write(tester, 'Beli pakan');
    await write(tester, 'siput', row: 1);
    await settle(tester, 2);
    final count = pad(tester).strokes.length;
    tester.view.physicalSize = const Size(800, 360);
    await settle(tester, 6);
    expect(tester.takeException(), isNull);
    await shot(tester, 'ink17');
    // All of it in one row now.
    expect(pad(tester).strokes, hasLength(count));
    expect(paper(tester).sheet.lastOf(pad(tester).strokes), 0);
    await write(tester, 'Hill', from: 90);
    await settle(tester, 4);
    tester.view.physicalSize = const Size(360, 800);
    await settle(tester, 6);
    await shot(tester, 'ink18');
    final HandSheetPainter(sheet: now, pad: HandPad(:strokes)) = paper(tester);
    expect(now.lastOf(strokes), greaterThan(0));
    expect(Hand.widthOf(strokes), lessThan(now.room + 1));
    await tester.tap(find.byTooltip('Back'));
    await becomes(
      tester,
      () => plan().tasks[0]?.hand?.rows.single.length,
      count + writtenRow('Hill').length,
    );
  });

  for (final each in [PlanEach.week, PlanEach.month, PlanEach.year]) {
    testWidgets('a sheet for the page of a ${each.name}', (tester) async {
      await begin(tester, each: each);
      await press(tester, RegExp('Write here'));
      await write(tester, 'Beli pakan');
      await write(tester, 'siput', row: 1);
      await settle(tester, 6);
      await shot(tester, 'ink4${each.index}');
      // So near that the line can be read.
      expect(seen(tester), isNotNull);
      await tester.tap(find.byTooltip('Back'));
      await becomes(
        tester,
        () => shelf.plans.entries.values.singleOrNull?.hand?.strokes.length,
        writtenRow('Beli pakan').length + writtenRow('siput').length,
      );
      await settle(tester, 6);
      await shot(tester, 'ink5${each.index}');
    });
  }

  for (final (name, size, large) in [
    ('small', Size(360, 640), 1.0),
    ('small, large letters', Size(360, 640), 1.3),
    ('lying down, small', Size(640, 360), 1.0),
    ('lying down, large letters', Size(915, 412), 1.3),
  ]) {
    testWidgets('a sheet on a phone that’s $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = large;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await begin(
        tester,
        size: size,
        look: const PlanLook(paper: Color(0xFF2E2A33)),
        entries: [
          one(PlanKind.plan, 540, 'x', hand: written('Beli pakan siput dan pasir halus sekali')),
        ],
      );
      await press(tester, RegExp(r'\bx$'));
      await shot(tester, 'ink30${size.width.round()}${large == 1 ? '' : 'l'}');
      expect(tester.takeException(), isNull);
      // It's where the words end: there's room to go on.
      final HandSheetPainter(sheet: laid, pad: HandPad(:strokes), :top) = paper(tester);
      final last = laid.rowsOf(strokes).last;
      final shown = tester.getSize(sheet()).height / paper(tester).dot;
      expect(last.line!.box.bottom, lessThan(top.value + shown));
      final free = laid.filled(strokes, laid.lastOf(strokes)) > 0.6;
      if (free) expect(last.end + Hand.high, lessThan(top.value + shown + 1));
      await write(
        tester,
        'Hill',
        down: free ? last.end : last.from,
        from: free ? 1 : last.line!.box.right + 4,
      );
      await settle(tester, 6);
      await shot(tester, 'ink31${size.width.round()}${large == 1 ? '' : 'l'}');
      await tester.tap(find.byTooltip('Back'));
      await becomes(
        tester,
        () => plan().plans.single.hand?.rows.single.length,
        written('Beli pakan siput dan pasir halus sekali').rows.single.length +
            writtenRow('Hill').length,
      );
    });
  }

  for (final down in [false, true]) {
    testWidgets('a tablet ${down ? 'lying down' : 'upright'}: a pen writes right away', (
      tester,
    ) async {
      appLanguage = AppLanguage.indonesian;
      reader.says = ['Cari batu hitam'];
      await begin(
        tester,
        size: down ? const Size(1194, 834) : const Size(820, 1180),
        entries: [
          one(PlanKind.task, 0, 'Siram bonsai', hand: written('Siram bonsai')),
          one(PlanKind.task, 1, 'order a cake'),
          one(PlanKind.plan, 540, 'Jemput adik', on: DateTime(2027, 1, 7)),
        ],
      );
      await shot(tester, down ? 'ink21' : 'ink20');
      final at = shelf.plans;
      final out = await tester.runAsync(() => shelf.dayOn(shelf.bookById('b1')!, day));
      final next = await tester.runAsync(
        () => shelf.dayOn(shelf.bookById('b1')!, DateTime(2027, 1, 7)),
      );
      final free = HandLine(out!.$1.lineAt('plan.task.2')!, 0);
      const pen = PointerDeviceKind.stylus;
      await draw(
        tester,
        writtenRow('Cari batu hitam'),
        (point) => onPage(tester, free.onPage(point + const Offset(1, 0))),
        kind: pen,
      );
      await shot(tester, down ? 'ink23' : 'ink22');
      // And right on to the next line, while the one before is still to be kept.
      final below = HandLine(out.$1.lineAt('plan.task.3')!, 0);
      await draw(
        tester,
        writtenRow('Hill'),
        (point) => onPage(tester, below.onPage(point + const Offset(1, 0))),
        kind: pen,
      );
      await becomes(tester, () => plan().tasks[2]?.text, 'Cari batu hitam');
      // All of it, also what went past the edge of the paper.
      int strokesOf(PlanEntry? one) => one?.hand?.rows.single.length ?? 0;
      expect(strokesOf(plan().tasks[2]), writtenRow('Cari batu hitam').length);
      await becomes(tester, () => strokesOf(plan().tasks[3]), writtenRow('Hill').length);
      expect(at.penned, isEmpty);

      // Beside the lines and over letters it stays on the page as it is.
      final typed = HandLine(out.$1.lineAt('plan.task.1')!, 0);
      await draw(
        tester,
        const [
          Stroke(
            nib: Nib.pen,
            color: Color(0xFF000000),
            size: 1,
            points: [Offset(2, 9), Offset(20, 8.4), Offset(40, 9)],
          ),
        ],
        (point) => onPage(tester, typed.onPage(point)),
        kind: pen,
      );
      await settle(tester, 10);
      expect(plan().tasks[1]!.text, 'order a cake');
      expect(plan().tasks[1]!.hand, isNull);
      Future<void> loose(int count) async {
        late Leaf leaf;
        int there() => leaf.things.where((one) => one is Ink && !isPlanned(one.id)).length;
        for (var i = 0; i < 200; i++) {
          leaf = (await tester.runAsync(() => shelf.read(planPage('b1', day))))!;
          if (there() == count) break;
          await settle(tester, 1);
        }
        expect(there(), count);
        await settle(tester, 4);
      }

      await loose(1);
      await tester.tap(find.byTooltip('Batalkan'));
      await loose(0);
      await tester.tap(find.byTooltip('Ulangi'));
      await loose(1);
      await settle(tester, 20);
      await shot(tester, down ? 'ink25' : 'ink24');

      // From then on a finger only moves the page, until it's told to write.
      final strokes = plan().tasks[2]!.hand!.rows.single.length;
      await draw(
        tester,
        writtenRow('Hill'),
        (point) => onPage(tester, free.onPage(point + const Offset(40, 0))),
      );
      await settle(tester, 10);
      expect(plan().tasks[2]!.hand!.rows.single, hasLength(strokes));

      if (!down) return;
      // The day beside it: written there as well, and it's that one's.
      final other = HandLine(next!.$1.lineAt('plan.task.0')!, 0);
      final corner = tester.renderObject<RenderBox>(ink()).localToGlobal(Offset.zero);
      final dot = painter(tester).dot;
      await draw(
        tester,
        writtenRow('Hill'),
        // Seen from the day that was worked on until now.
        (point) =>
            corner +
            (other.onPage(point + const Offset(2, 0)) + Offset(BookSize.a5.width, 0)) * dot,
        kind: pen,
      );
      await becomes(
        tester,
        () => strokesOf(plan(DateTime(2027, 1, 7)).tasks[0]),
        writtenRow('Hill').length,
      );
      await shot(tester, 'ink26');
    });
  }
}
