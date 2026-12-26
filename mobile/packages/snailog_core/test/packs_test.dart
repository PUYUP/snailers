import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_card.dart';
import 'package:snailog_core/src/features/live/presentation/creation_detail.dart';
import 'package:snailog_core/src/features/packs/pack_page.dart';
import 'package:snailog_core/src/features/packs/pack_picker.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/packs/moments.dart';
import 'package:snailog_core/src/ui/packs/motif.dart';
import 'package:snailog_core/src/ui/packs/pack.dart';
import 'package:snailog_core/src/ui/washi.dart';

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';

WashiPack pack(String id) => WashiPack.of(id);

void main() {
  test('every pack is complete, under a name of its own', () {
    expect({for (final one in WashiPack.all) one.id}, hasLength(WashiPack.all.length));
    expect({for (final one in WashiPack.all) one.label}, hasLength(WashiPack.all.length));
    for (final one in WashiPack.all) {
      expect(one.tapes, hasLength(4), reason: one.label);
      expect(one.stickers, hasLength(2), reason: one.label);
      // What the server takes.
      expect(one.id, matches(RegExp(r'^[-a-z0-9]{0,32}$')));
      // Dark words on it can be read.
      expect(one.paper.computeLuminance(), greaterThan(0.6), reason: one.label);
    }
    expect(
      [
        for (final one in WashiPack.all)
          if (one.free) one.label,
      ],
      ['Everyday', 'Café'],
    );
  });

  test('one from a newer version looks like every day', () {
    expect(WashiPack.of('not-made-yet').isEveryday, isTrue);
    expect(WashiPack.of('').label, 'Everyday');
  });

  test('every motif can be drawn and stays in its box', () {
    for (final one in WashiPack.all) {
      for (final motif in [
        one.motif,
        for (final tape in one.tapes) tape.motif,
        for (final (motif, _) in one.stickers) motif,
      ]) {
        for (final shape in motif.shapes) {
          final box = svgPath(shape.path).getBounds();
          expect(box.isEmpty && box.longestSide == 0, isFalse, reason: shape.path);
          expect(
            const Rect.fromLTWH(-20, -20, 64, 64).intersect(box),
            box,
            reason: '${one.label}: ${shape.path}',
          );
        }
      }
    }
  });

  test('paths: lines, curves and arcs, from where they are or not', () {
    expect(svgPath('M2 3h4v5H1z').getBounds(), const Rect.fromLTRB(1, 3, 6, 8));
    expect(svgPath('M2-3l4 .5.5-1').getBounds(), const Rect.fromLTRB(2, -3.5, 6.5, -2.5));
    expect(svgPath('M0 0 4 4 8 0').getBounds(), const Rect.fromLTRB(0, 0, 8, 4));
    final circle = svgPath('M7 12a5 5 0 1 0 10 0a5 5 0 1 0-10 0z');
    expect(circle.contains(const Offset(12, 8)), isTrue);
    expect(circle.contains(const Offset(16, 16)), isFalse);
  });

  test('a moment is free on its days and not after', () {
    expect(isMoment(pack('new-year'), DateTime(2026, 12, 29)), isFalse);
    expect(isMoment(pack('new-year'), DateTime(2026, 12, 30, 8)), isTrue);
    expect(isMoment(pack('new-year'), DateTime(2027, 1, 2, 23)), isTrue);
    expect(isMoment(pack('new-year'), DateTime(2027, 1, 3)), isFalse);
    // All of Ramadan; then Eid takes over for a week.
    expect(isMoment(pack('ramadan'), DateTime(2027, 2, 25)), isTrue);
    expect(isMoment(pack('ramadan'), DateTime(2027, 3, 11)), isFalse);
    expect(isMoment(pack('eid'), DateTime(2027, 3, 14)), isTrue);
    // Never one of its own.
    expect(momentOf(pack('egypt'), DateTime(2027)), isNull);
    expect(momentOf(pack('mothers-day'), DateTime(2027, 3))?.day, DateTime(2027, 5, 9));
    expect(momentOf(pack('mothers-day'), DateTime(2027, 6))?.day, DateTime(2027, 12, 22));
  });

  test('Easter', () {
    expect(easterOf(2027), DateTime(2027, 3, 28));
    expect(easterOf(2028), DateTime(2028, 4, 16));
    expect(easterOf(2029), DateTime(2029, 4));
    expect(easterOf(2030), DateTime(2030, 4, 21));
  });

  test('what comes next is first', () {
    expect(
      [for (final (pack, _) in comingUp(DateTime(2026, 12, 27))) pack.label],
      ['New Year', 'Lunar New Year', 'Ramadan'],
    );
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(402, 874),
    double text = 1,
    bool dark = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          feedApiProvider.overrideWithValue(fakeFeed()),
          collectionApiProvider.overrideWithValue(emptyCollection()),
        ],
        child: MaterialApp.router(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          routerConfig: GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => PackScope(pack: pack('sakura'), child: page),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  FeedItem creation(String pack) => FeedItem.fromJson({...feedItemJson(), 'pack': pack});

  testWidgets('a creation wears its own pack, whatever the app is in', (tester) async {
    Color ground() => Theme.of(tester.element(find.byType(DottedPage))).scaffoldBackgroundColor;
    WashiPack worn() => PackScope.of(tester.element(find.byType(DottedPage)));

    await pump(tester, CreationDetail(item: creation('batik')));
    expect(worn().id, 'batik');
    expect(ground(), pack('batik').paper);

    await pump(tester, CreationDetail(item: creation('')));
    expect(worn().isEveryday, isTrue);
    expect(ground(), AppTheme.light().scaffoldBackgroundColor);

    // Only a hint of its paper in the dark.
    await pump(tester, CreationDetail(item: creation('batik')), dark: true);
    expect(ground().computeLuminance(), lessThan(0.06));
  });

  testWidgets('a card in the feed too; those without one are as they were', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: ListView(children: [FeedCard(item: creation('eid'))]),
      ),
    );
    expect(tester.widget<Card>(find.byType(Card)).color, pack('eid').paper);
    expect(find.byType(PackStrip), findsOneWidget);
    await pump(
      tester,
      Scaffold(
        body: ListView(children: [FeedCard(item: creation(''))]),
      ),
    );
    expect(tester.widget<Card>(find.byType(Card)).color, isNull);
    expect(find.byType(PackStrip), findsNothing);
  });

  testWidgets('one is picked from the row, or from all of them', (tester) async {
    var picked = pack('batik');
    await pump(
      tester,
      Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) =>
              PackPicker(value: picked, onChanged: (pack) => setState(() => picked = pack)),
        ),
      ),
    );
    // The one it has comes first.
    expect(tester.getTopLeft(find.byKey(const Key('pack-batik'))).dx, lessThan(20));
    await tester.tap(find.byKey(const Key('pack-everyday')));
    await tester.pumpAndSettle();
    expect(picked.isEveryday, isTrue);

    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    final maya = find.byKey(const Key('pack-maya'));
    await tester.ensureVisible(maya);
    await tester.pumpAndSettle();
    await tester.tap(maya);
    await tester.pumpAndSettle();
    expect(picked.isEveryday, isTrue); // only looked at
    await tester.tap(find.text('Use Maya'));
    await tester.pumpAndSettle();
    expect(picked.id, 'maya');
    expect(tester.getTopLeft(find.byKey(const Key('pack-maya'))).dx, lessThan(20));
  });

  testWidgets('all of them fit any screen and text size', (tester) async {
    for (final (size, text) in [
      (const Size(320, 520), 2.0),
      (const Size(402, 874), 1.0),
      (const Size(844, 390), 1.3),
      (const Size(1200, 800), 1.0),
    ]) {
      await pump(tester, const PackPage(), size: size, text: text, dark: size.width > 1000);
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.byKey(const Key('pack-17-august'), skipOffstage: false), findsOneWidget);
    }
  });
}
