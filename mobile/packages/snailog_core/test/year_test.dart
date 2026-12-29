import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart'
    show myProfileProvider;
import 'package:snailog_core/src/features/stats/stats_providers.dart';
import 'package:snailog_core/src/features/share/share_studio.dart';
import 'package:snailog_core/src/features/stats/year_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'stats_test.dart' show nothing, statsJson;
import 'support/fake_collection.dart';
import 'support/hobbies.dart';

void main() {
  test('December looks back on this year, January on the last', () {
    expect(yearToRecap(DateTime(2026, 12, 1)), 2026);
    expect(yearToRecap(DateTime(2027, 1, 31)), 2026);
    expect(yearToRecap(DateTime(2027, 2, 1)), isNull);
    expect(yearToRecap(DateTime(2026, 11, 30)), isNull);
  });

  Future<List<Uint8List>> pump(WidgetTester tester, Map<String, Object?> json) async {
    final shared = <Uint8List>[];
    tester.view
      ..physicalSize = const Size(1206, 2622)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          statsProvider.overrideWith((ref, range) async {
            expect((range.start, range.end), (DateTime(2026), DateTime(2026, 12, 31)));
            return Stats.fromJson(json);
          }),
          collectionApiProvider.overrideWithValue(emptyCollection()),
          sharePictureProvider.overrideWithValue((png, _) async => shared.add(png)),
          myProfileProvider.overrideWith(
            (ref) async => const Profile(
              handle: 'ana',
              name: 'Ana',
              bio: '',
              avatar: null,
              whoComments: WhoCommentsEnum.everyone,
              webPage: false,
              webUrl: null,
            ),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const YearPage(year: 2026)),
      ),
    );
    await tester.pumpAndSettle();
    return shared;
  }

  testWidgets('the year is told page by page, each one a picture to share', (tester) async {
    final shared = await pump(tester, statsJson());
    expect(find.text('My journal year'), findsOneWidget);
    for (final words in [
      'things, start to finish',
      '9 h 40 m',
      'What I kept reaching for',
      'December', // 9 creations against November's 8
      'That was 2026',
    ]) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text(words), findsOneWidget);
    }
    // The left side goes back.
    await tester.tapAt(const Offset(40, 400));
    await tester.pumpAndSettle();
    expect(find.text('December'), findsOneWidget);

    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(find.text('December'), findsOneWidget); // that page, to dress up
    await tester.tap(find.byKey(const Key('look-night')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Share'));
      for (var i = 0; i < 100 && shared.isEmpty; i++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    await tester.pumpAndSettle();
    expect(shared, hasLength(1));
  });

  testWidgets('a year with nothing in it says so', (tester) async {
    await pump(tester, nothing);
    expect(find.text('A quiet year'), findsOneWidget);
    expect(find.text('Share'), findsNothing);
  });
}
