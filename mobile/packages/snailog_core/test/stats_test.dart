import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart'
    show myProfileProvider;
import 'package:snailog_core/src/features/stats/stats_page.dart';
import 'package:snailog_core/src/features/stats/stats_providers.dart';
import 'package:snailog_core/src/features/share/share_studio.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/hobbies.dart';

class MockStatsClient extends Mock implements StatsClient {}

Map<String, Object?> favourite(String name, int creations, {String kind = 'consumable'}) => {
  'item': {
    'id': '01900000-0000-7000-8000-${name.hashCode.toString().padLeft(12, '0')}',
    'name': name,
    'kind': kind,
    'unit': '',
    'thumbnail': null,
  },
  'creations': creations,
  'quantity': kind == 'durable' ? null : creations * 2,
};

Map<String, Object?> statsJson([Map<String, Object?> extra = const {}]) => {
  'start': '2026-11-01',
  'end': '2026-12-25',
  'minutes': 580,
  'minutes_before': null,
  'timed': 8,
  'longest': 101,
  'currency': 'IDR',
  'spent': '2670500.00',
  'spent_before': null,
  'spent_other': <Object>[],
  'purchases': 52,
  'shops': [
    for (final (i, shop) in [
      'Tokopedia',
      'Gramedia',
      'Shopee',
      'Bazaar',
      'Daiso',
      for (var n = 1; n <= 40; n++) 'Shop $n',
    ].indexed)
      {'place': shop, 'total': '${500000 - i * 1000}.00'},
  ],
  'cost_per_creation': '10196.91',
  'creation_costs': [
    for (final (i, name) in ['Trip', 'Garden', 'Cookies', 'Autumn', 'Letters', 'Cats'].indexed)
      {'item': favourite(name, 0, kind: 'creation')['item'], 'cost': '${30000 - i * 4000}.40'},
  ],
  'creations': 49,
  'creations_before': null,
  'likes': 3,
  'materials': [
    for (final (i, name) in ['Film', 'Memo', 'Washi', 'Kraft', 'Sage'].indexed)
      favourite(name, 13 - i),
  ],
  'tools': [favourite('Notebook', 37, kind: 'durable')],
  'tags': [
    {'name': 'recap', 'count': 5},
  ],
  'active_days': 50,
  'best_streak': 26,
  'days': [
    {'date': '2026-12-20', 'count': 7},
  ],
  'weekdays': [5, 3, 6, 13, 3, 1, 19],
  'hours': [for (var h = 0; h < 24; h++) h > 20 ? 10 : 0],
  'bucket': 'month',
  'buckets': [
    {'start': '2026-11-01', 'minutes': 79, 'spent': '39500.00', 'creations': 8},
    {'start': '2026-12-01', 'minutes': 252, 'spent': '218000.00', 'creations': 9},
  ],
  'waiting_count': 1,
  'waiting': [favourite('Spare', 0)['item']],
  ...extra,
};

final nothing = statsJson({
  'minutes': 0,
  'timed': 0,
  'purchases': 0,
  'spent': '0.00',
  'shops': <Object>[],
  'creations': 0,
  'active_days': 0,
  'days': <Object>[],
  'materials': <Object>[],
  'tools': <Object>[],
  'waiting_count': 0,
  'waiting': <Object>[],
});

void main() {
  late MockStatsClient api;
  final asked = <(String?, String?)>[];
  final shared = <Uint8List>[];

  setUpAll(() => registerFallbackValue(StatsRetrieveModule.journaling));

  setUp(() {
    api = MockStatsClient();
    asked.clear();
    shared.clear();
  });

  void answer(Map<String, Object?> Function(String? start) json) =>
      when(
        () => api.statsRetrieve(
          module: any(named: 'module'),
          start: any(named: 'start'),
          end: any(named: 'end'),
          utcOffset: any(named: 'utcOffset'),
        ),
      ).thenAnswer((call) async {
        final start = call.namedArguments[#start] as String?;
        asked.add((start, call.namedArguments[#end] as String?));
        return Stats.fromJson(json(start));
      });

  Future<void> pump(WidgetTester tester, {Size size = const Size(402, 4200)}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          statsApiProvider.overrideWithValue(api),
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
        child: MaterialApp(theme: AppTheme.light(), home: const StatsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('all time by default: time, money, creations and favourites', (tester) async {
    answer((_) => statsJson());
    await pump(tester);
    expect(asked, [(null, null)]);
    for (final text in [
      '9 h 40 m',
      '49',
      'IDR 2,670,500',
      'Film',
      'Night owl',
      'mostly on Sundays',
      '1 never used yet',
      'about IDR 10,197 of materials in each creation',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('vs before'), findsNothing);

    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.text('Notebook'), findsOneWidget);
    expect(find.text('Film'), findsNothing);

    expect(find.text('Daiso'), findsNothing);
    await tester.tap(find.text('Show more (41)'));
    await tester.pumpAndSettle();
    expect(find.text('Daiso'), findsOneWidget);
    expect(find.text('Shop 40'), findsNothing); // a part at a time
  });

  testWidgets('each creation shows what its materials cost, the dearest first', (tester) async {
    answer((_) => statsJson());
    await pump(tester);
    expect(find.text('IDR 30,000'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Trip')).dy,
      lessThan(tester.getCenter(find.text('Garden')).dy),
    );
    expect(find.text('Cats'), findsNothing);
    await tester.tap(find.text('1 more'));
    await tester.pumpAndSettle();
    expect(find.text('IDR 10,000'), findsOneWidget);
  });

  testWidgets('a column tells its value, of the measure they chose', (tester) async {
    answer((_) => statsJson());
    await pump(tester);
    expect(find.text('4 h 12 m'), findsOneWidget);
    await tester.tap(find.text('Money'));
    await tester.pumpAndSettle();
    expect(find.text('IDR 218,000'), findsOneWidget);
    await tester.tap(find.text('Nov').first);
    await tester.pumpAndSettle();
    expect(find.text('IDR 39,500'), findsOneWidget);
  });

  testWidgets('another period compares with the one before', (tester) async {
    answer(
      (start) => start == null
          ? statsJson()
          : statsJson({'minutes_before': 290, 'spent_before': '0.00', 'creations_before': 98}),
    );
    await pump(tester);
    await tester.tap(find.text('1 year'));
    await tester.pumpAndSettle();
    final (start, end) = asked.last;
    expect(DateTime.parse(end!).difference(DateTime.parse(start!)).inDays, anyOf(364, 365));
    expect(find.text('100% vs before'), findsOneWidget);
    expect(find.text('50% vs before'), findsOneWidget);
    // Nothing spent before: nothing to compare with.
    expect(find.textContaining('vs before'), findsNWidgets(2));
  });

  testWidgets('nothing in those days says so, and has nothing to share', (tester) async {
    answer((_) => nothing);
    await pump(tester);
    expect(find.text('Nothing in these days'), findsOneWidget);
    expect(find.byTooltip('Share'), findsNothing);
  });

  testWidgets('the shared picture leaves money out until asked', (tester) async {
    answer((_) => statsJson());
    await pump(tester, size: const Size(402, 874));
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(find.text('My journal'), findsOneWidget);
    expect(find.text('snailog journal · @ana'), findsOneWidget);
    expect(find.text('IDR 2,670,500'), findsNothing);
    await tester.tap(find.text('Money'));
    await tester.pumpAndSettle();
    expect(find.text('IDR 2,670,500'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Share'));
      for (var i = 0; i < 50 && shared.isEmpty; i++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    });
    final png = shared.single;
    final size = ByteData.sublistView(png, 16, 24);
    expect((size.getUint32(0), size.getUint32(4)), (1080, 1920));

    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();
    expect(find.text('13× Film'), findsOneWidget);
  });

  testWidgets('fits a narrow phone with large text', (tester) async {
    answer((_) => statsJson({'minutes_before': 290, 'creations_before': 98, 'spent_before': '5'}));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, size: const Size(330, 6000));
    expect(tester.takeException(), isNull);
  });
}
