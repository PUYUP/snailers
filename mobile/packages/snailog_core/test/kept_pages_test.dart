import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailog_core/src/features/collection/presentation/item_detail_page.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/kept/kept_bar.dart';
import 'package:snailog_core/src/features/kept/kept_collection.dart';
import 'package:snailog_core/src/features/kept/kept_page.dart';
import 'package:snailog_core/src/features/kept/kept_pictures.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart' show Json;
import 'package:snailog_core/src/features/kept/kept_store.dart';
import 'package:snailog_core/src/features/live/presentation/creation_page.dart';
import 'package:snailog_core/src/features/modules/hobbies.dart';
import 'package:snailog_core/src/features/profile/presentation/home_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_collection.dart';
import 'support/hobbies.dart';
import 'support/shots.dart';

/// Only how it is, and what's asked of it.
class _Kept extends KeptCollection {
  _Kept(this.first);

  final KeptNow first;
  final asked = <String>[];

  @override
  KeptNow build() => first;

  set is_(KeptNow now) => state = now;

  @override
  bool get isOn => true;

  @override
  Future<void> count() async => asked.add('count');

  @override
  Future<void> now() async => asked.add('now');

  @override
  Future<void> tryAgain(KeptAct act) async => asked.add('again ${act.number}');

  @override
  Future<void> letGo(KeptAct act) async => asked.add('let go ${act.number}');

  @override
  Future<void> getPictures({bool asked = false}) async => this.asked.add('pictures $asked');
}

class _Auth extends AuthController {
  bool out = false;

  @override
  Future<AuthStatus> build() async => AuthStatus.signedIn;

  @override
  Future<void> signOut() async => out = true;
}

KeptAct _act(
  int number,
  String name,
  String type,
  Json payload, {
  String? refused,
  Duration ago = const Duration(minutes: 5),
}) {
  final at = DateTime.now().subtract(ago);
  return KeptAct(
    number: number,
    id: 'act-$number',
    at: at,
    method: 'POST',
    path: '/',
    body: const {},
    items: {'item-$number': name},
    event: {
      'id': 'event-$number',
      'item': 'item-$number',
      'type': type,
      'payload': payload,
      'occurred_at': at.toUtc().toIso8601String(),
      'recorded_at': at.toUtc().toIso8601String(),
      'thumbnail': null,
    },
    refused: refused,
  );
}

final _bought = _act(1, 'Sakura washi', 'acquired', {'units': 2, 'place': 'Toko A'});
final _used = _act(2, 'Glue stick', 'used', {
  'creation': {'id': 'c', 'name': 'December'},
}, ago: const Duration(hours: 3));
final _refused = _act(3, 'Dried flowers', 'stock_adjusted', {
  'delta': -4,
  'reason': 'lost',
}, refused: 'Only 3 left of Dried flowers; can’t use 4.');

void main() {
  late _Kept kept;
  late GoRouter router;
  setUpAll(loadLetters);

  Future<void> open(
    WidgetTester tester,
    Widget page,
    KeptNow now, {
    List<Override> more = const [],
  }) {
    kept = _Kept(now);
    router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => page),
        GoRoute(path: '/profile/kept', builder: (_, _) => const Text('the page about it')),
      ],
    );
    addTearDown(router.dispose);
    return tester.pumpWidget(
      ProviderScope(
        retry: neverByItself,
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          keptProvider.overrideWith(() => kept),
          ...more,
        ],
        child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
      ),
    );
  }

  testWidgets('the strip says nothing when there’s nothing to say', (tester) async {
    await open(
      tester,
      const Scaffold(body: Column(children: [KeptBar()])),
      const KeptNow(whole: true),
    );
    expect(tester.getSize(find.byType(KeptBar)), Size.zero);
    expect(find.byType(Icon), findsNothing);

    kept.is_ = const KeptNow(offline: true);
    await tester.pump();
    expect(find.text('No connection: this is what your phone keeps'), findsOneWidget);
    kept.is_ = KeptNow(offline: true, acts: [_bought, _used]);
    await tester.pump();
    expect(find.text('No connection · 2 kept, sent later'), findsOneWidget);
    kept.is_ = KeptNow(acts: [_bought]);
    await tester.pump();
    expect(find.text('Sending…'), findsOneWidget);
    kept.is_ = KeptNow(acts: [_bought, _refused]);
    await tester.pump();
    expect(find.text('1 change couldn’t be saved'), findsOneWidget);
    await tester.tap(find.byType(KeptBar));
    await tester.pumpAndSettle();
    expect(find.text('the page about it'), findsOneWidget);
  });

  testWidgets('the page tells what waits and what wasn’t taken', (tester) async {
    // Its own letters aren't as wide as those of a test.
    tester.view.physicalSize = Size(1080, shots.isEmpty ? 4200 : 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await open(
      tester,
      const KeptPage(),
      KeptNow(
        offline: true,
        whole: true,
        acts: [_bought, _used, _refused],
        stock: const KeptStock(items: 312, pictures: 540, here: 389, bytes: 23 << 20),
      ),
    );
    await tester.pump();
    expect(kept.asked, ['count']);
    expect(find.text('No connection right now'), findsOneWidget);
    expect(find.text('Photos on this phone, in small: 389 of 540'), findsOneWidget);
    expect(find.text('312 items · 23 MB of photos'), findsOneWidget);
    // They can't come now.
    expect(find.text('Get them now'), findsNothing);
    expect(find.text('Bought 2 at Toko A'), findsOneWidget);
    expect(find.text('Used in “December”'), findsOneWidget);
    expect(find.text('Lost -4'), findsOneWidget);
    expect(find.text('Only 3 left of Dried flowers; can’t use 4.'), findsOneWidget);
    await shot(tester, 'kept-offline');

    await tester.tap(find.text('Try now'));
    await tester.pump();
    expect(kept.asked.last, 'now');
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(kept.asked.last, 'again 3');
    // Letting go is asked about first.
    await tester.tap(find.text('Let it go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(kept.asked.last, 'again 3');
    await tester.tap(find.text('Let it go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Let it go').last);
    await tester.pumpAndSettle();
    expect(kept.asked.last, 'let go 3');
  });

  testWidgets('with a connection the photos can be got right away', (tester) async {
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    const some = KeptStock(items: 1, pictures: 4, here: 1, bytes: 300000);
    await open(tester, const KeptPage(), const KeptNow(whole: true, stock: some));
    await tester.pump();
    expect(find.text('Your collection is on this phone'), findsOneWidget);
    expect(find.text('Try now'), findsNothing);
    await shot(tester, 'kept-online');
    await tester.tap(find.text('Get them now'));
    expect(kept.asked.last, 'pictures true');
    kept.is_ = const KeptNow(whole: true, stock: some, fetching: true);
    await tester.pump();
    expect(find.text('They’re coming in…'), findsOneWidget);
    expect(find.text('Get them now'), findsNothing);
    kept.is_ = const KeptNow(
      whole: true,
      stock: KeptStock(items: 1, pictures: 4, here: 4, bytes: 900000),
    );
    await tester.pump();
    expect(find.text('All photos are on this phone too, in small.'), findsOneWidget);
    expect(find.text('1 item · 0.9 MB of photos'), findsOneWidget);
    // Thousands of them don't all fit: nothing to wait for, and nothing to press.
    kept.is_ = const KeptNow(
      whole: true,
      stock: KeptStock(items: 900, pictures: 6000, here: 4100, bytes: 220 << 20, full: true),
    );
    await tester.pump();
    expect(find.text('That’s as many as fit. The covers come first.'), findsOneWidget);
    expect(find.text('Get them now'), findsNothing);
    kept.is_ = const KeptNow();
    await tester.pump();
    expect(find.text('Your collection is on its way to this phone'), findsOneWidget);
  });

  testWidgets('hundreds that wait are built as they come into view', (tester) async {
    await open(
      tester,
      const KeptPage(),
      KeptNow(
        offline: true,
        whole: true,
        acts: [
          for (var n = 0; n < 400; n++) _act(n, 'Item $n', 'photo_added', {'photo': 'p'}),
        ],
      ),
    );
    await tester.pump();
    expect(find.text('Photo added').evaluate().length, lessThan(20));
    await tester.scrollUntilVisible(
      find.text('Item 60'),
      600,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Item 60'), findsOneWidget);
  });

  testWidgets('a card shows that something of it wasn’t sent yet', (tester) async {
    Widget card() => Scaffold(
      body: SizedBox(
        width: 200,
        child: ItemCard(
          item: Item.fromJson(itemJson(id: 'item-1')),
          onTap: () {},
        ),
      ),
    );
    await open(tester, card(), KeptNow(acts: [_bought]));
    expect(find.byIcon(Icons.cloud_upload_outlined), findsOneWidget);
    kept.is_ = const KeptNow();
    await tester.pump();
    expect(find.byIcon(Icons.cloud_upload_outlined), findsNothing);
  });

  group('a creation', () {
    ItemDetail creation() =>
        ItemDetail.fromJson(detailJson(itemJson(id: 'item-1', kind: 'creation', name: 'December')));
    List<Override> its() => [
      collectionApiProvider.overrideWithValue(emptyCollection()),
      itemProvider.overrideWith((ref, id) async => creation()),
    ];

    testWidgets('opens on the phone’s own page without a connection, and stays on it', (
      tester,
    ) async {
      await open(
        tester,
        const ItemPage(itemId: 'item-1'),
        const KeptNow(offline: true),
        more: its(),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(ItemDetailPage), findsOneWidget);
      expect(find.byType(CreationPage), findsNothing);
      kept.is_ = const KeptNow();
      await tester.pump();
      expect(find.byType(ItemDetailPage), findsOneWidget);
    });

    testWidgets('and on the one others see with a connection', (tester) async {
      await open(
        tester,
        const ItemPage(itemId: 'item-1'),
        const KeptNow(),
        more: [
          ...its(),
          snailogApiProvider.overrideWithValue(SnailogApiV1(Dio(BaseOptions(baseUrl: 'http://x')))),
        ],
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(CreationPage), findsOneWidget);
      // The connection goes while it's being read.
      kept.is_ = const KeptNow(offline: true);
      await tester.pump();
      expect(find.byType(CreationPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('signing out', () {
    late _Auth auth;
    Future<void> account(WidgetTester tester, KeptNow now) async {
      auth = _Auth();
      await open(
        tester,
        const HomePage(),
        now,
        more: [
          authControllerProvider.overrideWith(() => auth),
          meProvider.overrideWith(
            (ref) async => User(
              id: 'u1',
              name: 'Ana',
              email: 'ana@example.com',
              dateJoined: DateTime(2026, 12),
              hasPassword: true,
            ),
          ),
          myProfileProvider.overrideWith((ref) async => throw StateError('not asked')),
        ],
      );
      await tester.pump();
    }

    testWidgets('asks nothing when all was sent', (tester) async {
      await account(tester, const KeptNow(whole: true));
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pump();
      expect(auth.out, isTrue);
    });

    testWidgets('says what would wait on this phone', (tester) async {
      await account(tester, KeptNow(offline: true, acts: [_bought, _refused]));
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Changes that weren’t sent yet: 2.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(auth.out, isFalse);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
      await tester.pumpAndSettle();
      expect(auth.out, isTrue);
    });
  });
}
