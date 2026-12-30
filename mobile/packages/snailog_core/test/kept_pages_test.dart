import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/canvas/journal_stock.dart';
import 'package:snailog_core/src/features/canvas/journal_sync.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailog_core/src/features/collection/presentation/item_detail_page.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/kept/kept_bar.dart';
import 'package:snailog_core/src/features/kept/errand.dart';
import 'package:snailog_core/src/features/kept/kept_collection.dart';
import 'package:snailog_core/src/features/kept/kept_page.dart';
import 'package:snailog_core/src/features/kept/kept_pictures.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart' show Json;
import 'package:snailog_core/src/features/kept/kept_store.dart';
import 'package:snailog_core/src/features/live/presentation/creation_page.dart';
import 'package:snailog_core/src/features/live/application/live_outbox.dart';
import 'package:snailog_core/src/features/live/application/outbox_store.dart';
import 'package:snailog_core/src/features/modules/hobbies.dart';
import 'package:snailog_core/src/features/profile/presentation/home_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'package:snailog_core/src/features/video/video_store.dart' show videoStoreProvider;

import 'package:snailog_core/src/features/video/cloud/video_cloud.dart';

import 'support/fake_videos.dart';
import 'support/fake_collection.dart';
import 'support/hobbies.dart';
import 'support/shots.dart';

/// Only how it is, and what's asked of it.
class _Kept extends KeptCollection {
  _Kept(this.first);

  final KeptNow first;
  final wanted = <String>[];

  @override
  KeptNow build() => first;

  set is_(KeptNow now) => state = now;

  @override
  bool get isOn => true;

  @override
  Future<void> count() async => wanted.add('count');

  @override
  Future<void> now() async => wanted.add('now');

  @override
  Future<void> tryAgain(KeptAct act) async => wanted.add('again ${act.number}');

  @override
  Future<void> letGo(KeptAct act) async => wanted.add('let go ${act.number}');

  @override
  Future<void> getPictures({bool asked = false}) async => wanted.add('pictures $asked');
}

/// The digital journals, as far as the page asks for them.
class _Journals extends JournalSync {
  _Journals(this.first);

  final JournalKept first;
  final asked = <String>[];

  @override
  JournalKept build() => first;

  @override
  Future<void> count() async => asked.add('count');

  @override
  Future<void> now() async => asked.add('now');
}

/// The photos and notes of a live session.
class _Moments extends LiveOutbox {
  _Moments(this.first);

  final Outbox first;
  final wanted = <String>[];

  @override
  Outbox build() => first;

  set is_(Outbox now) => state = now;

  @override
  Future<void> send() async => wanted.add('send');

  @override
  Future<void> tryAgain(PendingMoment refused) async => wanted.add('again ${refused.id}');

  @override
  Future<bool> takeBack(String id) async {
    wanted.add('let go $id');
    return true;
  }
}

class _Stock extends JournalStocktaking {
  _Stock(this.first);

  final JournalStock? first;

  @override
  JournalStock? build() => first;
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
  late _Journals journals;
  late _Stock stock;
  late _Moments moments;
  late GoRouter router;
  setUpAll(loadLetters);

  Future<void> open(
    WidgetTester tester,
    Widget page,
    KeptNow now, {
    JournalStock? digital,
    JournalKept sent = JournalKept.waiting,
    Outbox live = (waiting: const [], refused: const [], sent: const [], offline: false),
    List<Override> more = const [],
  }) {
    kept = _Kept(now);
    journals = _Journals(sent);
    stock = _Stock(digital);
    moments = _Moments(live);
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
          journalSyncProvider.overrideWith(() => journals),
          journalStockProvider.overrideWith(() => stock),
          liveOutboxProvider.overrideWith(() => moments),
          videoStoreProvider.overrideWith((_) async => NoVideos()),
          tokenStorageProvider.overrideWithValue(NoTokens()),
          videoCloudProvider.overrideWith(StillVideoCloud.new),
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
    expect(find.text('No connection right now'), findsOneWidget);
    kept.is_ = const KeptNow(offline: true, whole: true);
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

  testWidgets('the strip counts what was made in a digital journal as well', (tester) async {
    const made = JournalStock(
      here: {JournalPart.pages: 14, JournalPart.postage: 5},
      waiting: {JournalPart.pages: 1, JournalPart.postage: 1},
      isSaved: false,
    );
    await open(
      tester,
      const Scaffold(body: Column(children: [KeptBar()])),
      const KeptNow(offline: true),
      digital: made,
    );
    expect(find.text('No connection · 2 kept, sent later'), findsOneWidget);
    kept.is_ = KeptNow(offline: true, acts: [_bought]);
    await tester.pump();
    expect(find.text('No connection · 3 kept, sent later'), findsOneWidget);
    // With a connection it's on its way by itself, as after every line that's written.
    kept.is_ = const KeptNow();
    await tester.pump();
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('what’s in the digital journals, and what of it waits', (tester) async {
    tester.view.physicalSize = Size(1080, shots.isEmpty ? 4200 : 3400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await open(
      tester,
      const KeptPage(),
      const KeptNow(
        offline: true,
        whole: true,
        stock: KeptStock(
          kinds: {'consumable': 25, 'durable': 9, 'creation': 5, 'wanted': 3},
          waiting: {'consumable': 2},
          pictures: 58,
          here: 58,
          bytes: 3 << 20,
        ),
      ),
      digital: const JournalStock(
        here: {
          JournalPart.books: 2,
          JournalPart.pages: 14,
          JournalPart.stickers: 12,
          JournalPart.postage: 5,
          JournalPart.washi: 0,
        },
        waiting: {JournalPart.pages: 1, JournalPart.postage: 1},
        isSaved: false,
      ),
    );
    await tester.pump();
    expect(kept.wanted, ['count']);
    expect(journals.asked, ['count']);
    expect(find.text('All photos (58) are on this phone too, in small.'), findsOneWidget);
    expect(find.text('Digital journal'), findsOneWidget);
    for (final (label, count) in [
      ('Materials', 25),
      ('Wishlist', 3),
      ('Books', 2),
      ('Pages', 14),
      ('Stickers', 12),
    ]) {
      expect(find.text(label), findsOneWidget);
      expect(find.text('$count'), findsOneWidget);
    }
    expect(find.text('Postage stamps'), findsOneWidget);
    expect(find.text('Not sent yet: 1'), findsNWidgets(2));
    // Of the collection as well.
    expect(find.text('Not sent yet: 2'), findsOneWidget);
    // Nothing is said about what there's none of.
    expect(find.text('Washi'), findsNothing);
    expect(
      find.text('Saved on this phone. It goes to your account as soon as it can.'),
      findsOneWidget,
    );
    await shot(tester, 'kept-digital');
    await tester.tap(find.text('Try now'));
    await tester.pump();
    expect((kept.wanted.last, journals.asked.last), ('now', 'now'));

    // All of it was sent: that there's no connection right now changes nothing about it.
    stock.tell(const JournalStock(here: {JournalPart.postage: 5}));
    kept.is_ = const KeptNow(
      offline: true,
      whole: true,
      stock: KeptStock(kinds: {'consumable': 25}),
    );
    await tester.pump();
    expect(find.textContaining('Not sent yet'), findsNothing);
    expect(find.text('Everything is saved to your account.'), findsOneWidget);
    // Nobody who has none has to read about them.
    stock.tell(const JournalStock());
    await tester.pump();
    expect(find.text('Digital journal'), findsNothing);
  });

  testWidgets('the page tells what waits and what wasn’t taken', (tester) async {
    // Its own letters aren't as wide as those of a test.
    tester.view.physicalSize = Size(1080, shots.isEmpty ? 4200 : 3400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await open(
      tester,
      const KeptPage(),
      KeptNow(
        offline: true,
        whole: true,
        acts: [_bought, _used, _refused],
        stock: const KeptStock(
          kinds: {'consumable': 300, 'creation': 12},
          pictures: 540,
          here: 389,
          bytes: 23 << 20,
        ),
      ),
    );
    await tester.pump();
    expect(kept.wanted, ['count']);
    expect(find.text('No connection right now'), findsOneWidget);
    expect(find.text('Photos on this phone, in small: 389 of 540'), findsOneWidget);
    expect(find.text('300'), findsOneWidget);
    expect(find.text('Photos take up 23 MB'), findsOneWidget);
    // They can't come now.
    expect(find.text('Get them now'), findsNothing);
    expect(find.text('Bought 2 at Toko A'), findsOneWidget);
    expect(find.text('Used in “December”'), findsOneWidget);
    expect(find.text('Lost -4'), findsOneWidget);
    expect(find.text('Only 3 left of Dried flowers; can’t use 4.'), findsOneWidget);
    await shot(tester, 'kept-offline');

    await tester.tap(find.text('Try now'));
    await tester.pump();
    expect(kept.wanted.last, 'now');
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(kept.wanted.last, 'again 3');
    // Letting go is asked about first.
    await tester.tap(find.text('Let it go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(kept.wanted.last, 'again 3');
    await tester.tap(find.text('Let it go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Let it go').last);
    await tester.pumpAndSettle();
    expect(kept.wanted.last, 'let go 3');
  });

  testWidgets('everything else that was done here is on the page too', (tester) async {
    tester.view.physicalSize = Size(1080, shots.isEmpty ? 9000 : 3800);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    KeptAct did(int number, Errand errand, {String? refused}) => KeptAct(
      number: number,
      id: 'act-$number',
      at: DateTime.now().subtract(Duration(minutes: 40 - number)),
      method: 'POST',
      path: '/api/v1/feed/x/like/',
      body: const {},
      errand: errand,
      refused: refused,
    );
    PendingMoment moment(String id, {String? note, String? photo, String? refused}) =>
        PendingMoment(
          id: id,
          sessionId: 's',
          at: DateTime.now().subtract(const Duration(minutes: 2)),
          note: note,
          photoName: photo,
          refused: refused,
        );
    await open(
      tester,
      const KeptPage(),
      KeptNow(
        offline: true,
        whole: true,
        acts: [
          did(1, const Errand(ErrandKind.like, about: 'Tuesday night')),
          did(2, const Errand(ErrandKind.comment, about: 'So pretty! Where is it from?')),
          did(3, const Errand(ErrandKind.follow, on: false, about: '@budi')),
          did(4, const Errand(ErrandKind.writing)),
          did(5, const Errand(ErrandKind.profile, about: '@taken'), refused: 'Somebody has it.'),
        ],
      ),
      live: (
        waiting: [
          moment('m1', note: 'Gluing the edge'),
          moment('m2', photo: 'a.jpg'),
        ],
        refused: [moment('m3', note: 'Too late', refused: 'This session has ended.')],
        sent: const [],
        offline: true,
      ),
    );
    await tester.pump();
    for (final text in [
      'Tuesday night',
      'Like',
      'So pretty! Where is it from?',
      'Comment',
      '@budi',
      'Taken back: Follow',
      'Time to write',
      'Gluing the edge',
      'Photo',
      'Somebody has it.',
      'This session has ended.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await shot(tester, 'kept-errands');
    await tester.tap(find.text('Try now'));
    await tester.pump();
    expect((kept.wanted.last, moments.wanted.last), ('now', 'send'));
    // In the order it was done in: the @handle first, then the note.
    await tester.tap(find.text('Try again').last);
    await tester.pump();
    expect(moments.wanted.last, 'again m3');
    await tester.tap(find.text('Let it go').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Let it go').last);
    await tester.pumpAndSettle();
    expect(moments.wanted.last, 'let go m3');
    expect(kept.wanted, isNot(contains(startsWith('let go'))));
  });

  testWidgets('the strip counts the photos and notes of a live session', (tester) async {
    PendingMoment moment(String id) => PendingMoment(id: id, sessionId: 's', at: DateTime.now());
    await open(
      tester,
      const Scaffold(body: Column(children: [KeptBar()])),
      const KeptNow(),
      live: (waiting: [moment('a'), moment('b')], refused: const [], sent: const [], offline: true),
    );
    expect(find.text('No connection · 2 kept, sent later'), findsOneWidget);
    // On its way as always.
    moments.is_ = (waiting: [moment('a')], refused: const [], sent: const [], offline: false);
    await tester.pump();
    expect(tester.getSize(find.byType(KeptBar)), Size.zero);
    moments.is_ = (waiting: const [], refused: [moment('a')], sent: const [], offline: false);
    await tester.pump();
    expect(find.text('1 change couldn’t be saved'), findsOneWidget);
  });

  testWidgets('with a connection the photos can be got right away', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    const some = KeptStock(kinds: {'consumable': 1}, pictures: 4, here: 1, bytes: 300000);
    await open(tester, const KeptPage(), const KeptNow(whole: true, stock: some));
    await tester.pump();
    expect(find.text('Everything has been sent'), findsOneWidget);
    expect(find.text('Try now'), findsNothing);
    await shot(tester, 'kept-online');
    await tester.tap(find.text('Get them now'));
    expect(kept.wanted.last, 'pictures true');
    kept.is_ = const KeptNow(whole: true, stock: some, fetching: true);
    await tester.pump();
    expect(find.text('They’re coming in…'), findsOneWidget);
    expect(find.text('Get them now'), findsNothing);
    kept.is_ = const KeptNow(
      whole: true,
      stock: KeptStock(kinds: {'consumable': 1}, pictures: 4, here: 4, bytes: 900000),
    );
    await tester.pump();
    expect(find.text('All photos (4) are on this phone too, in small.'), findsOneWidget);
    expect(find.text('Photos take up 0.9 MB'), findsOneWidget);
    // Thousands of them don't all fit: nothing to wait for, and nothing to press.
    kept.is_ = const KeptNow(
      whole: true,
      stock: KeptStock(
        kinds: {'consumable': 900},
        pictures: 6000,
        here: 4100,
        bytes: 220 << 20,
        full: true,
      ),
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
    Future<void> account(WidgetTester tester, KeptNow now, {JournalStock? digital}) async {
      auth = _Auth();
      await open(
        tester,
        const HomePage(),
        now,
        digital: digital,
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
      await account(
        tester,
        KeptNow(offline: true, acts: [_bought, _refused]),
        digital: const JournalStock(waiting: {JournalPart.postage: 1}, isSaved: false),
      );
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Changes that weren’t sent yet: 3.'), findsOneWidget);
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
