import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show Period, PeriodUnit;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart' hide Cloud;
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/packs/pack_choice.dart';
import 'package:snailog_core/src/features/packs/pack_page.dart';
import 'package:snailog_core/src/features/pro/pro_badge.dart';
import 'package:snailog_core/src/features/pro/pro_entry.dart';
import 'package:snailog_core/src/features/pro/pro_page.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/features/pro/pro_store.dart';
import 'package:snailog_core/src/features/profile/presentation/colors_page.dart';
import 'package:snailog_core/src/features/profile/presentation/home_page.dart';
import 'package:snailog_core/src/features/profile/presentation/mix_colors_page.dart';
import 'package:snailog_core/src/features/share/share_look.dart';
import 'package:snailog_core/src/features/share/share_studio.dart';
import 'package:snailog_core/src/features/sound/cloud/cloud.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/theme/palette_choice.dart';

import 'package:snailog_core/src/features/video/video_store.dart' show videoStoreProvider;
import 'package:snailog_core/src/features/video/cloud/video_cloud.dart';

import 'support/fake_videos.dart';
import 'support/hobbies.dart';
import 'support/shots.dart';

class MockProClient extends Mock implements ProClient {}

class MockLiveActions extends Mock implements LiveActions {}

const me = '01900000-0000-7000-8000-000000000001';

Pro pro({
  bool onSale = true,
  bool member = false,
  bool renews = true,
  bool trial = false,
  String store = 'play_store',
  bool sound = false,
  bool soundOnSale = false,
}) => Pro(
  onSale: onSale,
  member: member,
  customer: me,
  until: member ? DateTime.utc(2040, 1, 2, 12) : null,
  renews: member && renews,
  trial: trial,
  plan: member && store.isNotEmpty ? 'yearly' : '',
  store: member ? store : '',
  sound: member && sound,
  soundOnSale: soundOnSale,
);

/// Nothing is brought anywhere here.
class _StillCloud extends Cloud {
  @override
  CloudNow build() => const CloudNow();
}

class FakeStore implements ProStore {
  List<ProOffer> selling = const [
    ProOffer(plan: ProPlan.yearly, price: 'Rp149.000', amount: 149000, trialDays: 7),
    ProOffer(plan: ProPlan.monthly, price: 'Rp19.000', amount: 19000),
  ];
  List<ProOffer> sellingSound = const [
    ProOffer(plan: ProPlan.yearly, price: 'Rp219.000', amount: 219000, trialDays: 7),
    ProOffer(plan: ProPlan.monthly, price: 'Rp28.000', amount: 28000),
  ];
  final done = <String>[];
  bool agrees = true;
  ProStoreException? refuses;

  @override
  Future<void> open(String customer) async => done.add('open $customer');

  @override
  Future<List<ProOffer>> offers(String customer, {bool sound = false}) async =>
      sound ? sellingSound : selling;

  @override
  Future<bool> buy(String customer, ProOffer offer) async {
    done.add('buy ${offer.plan.name}${offer.amount > 200000 ? ' with sound' : ''} $customer');
    if (refuses case final error?) throw error;
    return agrees;
  }

  @override
  Future<void> restore(String customer) async => done.add('restore $customer');
}

void main() {
  late MockProClient api;
  late FakeStore store;
  var today = DateTime(2026, 12, 20);
  late SharedPreferences preferences;
  late ProviderContainer container;

  setUpAll(loadLetters);
  setUp(() {
    api = MockProClient();
    store = FakeStore();
  });

  Future<void> pump(
    WidgetTester tester,
    String at, {
    Pro? known,
    Map<String, Object> kept = const {},
    Size size = const Size(402, 3400),
    double text = 1,
    bool sells = true,
    bool dark = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({
      ...kept,
      if (known != null) 'pro': jsonEncode(known.toJson()),
    });
    preferences = await SharedPreferences.getInstance();
    final live = MockLiveActions();
    when(live.videoAllowance).thenAnswer(
      (_) async => VideoAllowance(
        limit: 30,
        used: 4,
        proLimit: 30,
        renewsAt: DateTime.utc(2027),
        made: const [],
      ),
    );
    final router = GoRouter(
      initialLocation: at,
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: ProEntry()),
        ),
        GoRoute(
          path: Routes.pro,
          builder: (_, state) => ProPage(sound: state.uri.queryParameters.containsKey('sound')),
        ),
        GoRoute(path: Routes.colors, builder: (_, _) => const ColorsPage()),
        GoRoute(path: Routes.mixColors, builder: (_, _) => const MixColorsPage()),
        GoRoute(path: Routes.washi, builder: (_, _) => const PackPage()),
        GoRoute(
          path: '/share',
          builder: (_, _) =>
              const ShareStudio(picture: SizedBox(width: 100, height: 100), sample: SnailSample()),
        ),
      ],
    );
    addTearDown(router.dispose);
    container = ProviderContainer(
      overrides: [
        hobbyProvider.overrideWithValue(journalApp),
        preferencesProvider.overrideWithValue(preferences),
        packClockProvider.overrideWithValue(() => today),
        proApiProvider.overrideWithValue(api),
        cloudProvider.overrideWith(_StillCloud.new),
        videoCloudProvider.overrideWith(StillVideoCloud.new),
        videoStoreProvider.overrideWith((_) async => NoVideos()),
        proStoreProvider.overrideWithValue(sells ? store : null),
        liveActionsProvider.overrideWithValue(live),
        meProvider.overrideWith(
          (ref) async => User(
            id: me,
            email: 'nala@x.test',
            name: 'Nala Putri',
            dateJoined: DateTime(2026),
            hasPassword: true,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('the page', () {
    testWidgets('has the prices of the store, and says what a trial turns into', (tester) async {
      await pump(tester, Routes.pro, known: pro());
      expect(find.text('Save 34%'), findsOneWidget);
      expect(find.text('Try 7 days for free'), findsOneWidget);
      expect(find.textContaining('then Rp149.000 a year. Cancel before then'), findsOneWidget);

      await tester.tap(find.byKey(const Key('plan-monthly')));
      await tester.pumpAndSettle();
      expect(find.text('Get snailog PRO'), findsOneWidget);
      expect(find.text('Rp19.000 a month, renewed by itself until you stop it.'), findsOneWidget);
    });

    testWidgets('buying makes a member of them, once the server knows', (tester) async {
      await pump(tester, Routes.pro, known: pro());
      final answers = [pro(), pro(member: true)];
      when(api.proRefreshCreate).thenAnswer((_) async => answers.removeAt(0));
      await tester.tap(find.byKey(const Key('buy-pro')));
      await tester.pump();
      expect(find.text('One moment…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(store.done, ['buy yearly $me']);
      expect(find.text('Thank you, Nala!'), findsOneWidget);
      expect(find.text('4 of 30'), findsOneWidget);
      expect(find.text('January 2, 2040'), findsOneWidget);
      expect(find.text('Manage in Google Play'), findsOneWidget);
      expect(preferences.getBool('pro_store_used'), isTrue);
    });

    testWidgets('a changed mind says nothing, a refusal says why', (tester) async {
      await pump(tester, Routes.pro, known: pro());
      store.agrees = false;
      await tester.tap(find.byKey(const Key('buy-pro')));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      store.refuses = const ProStoreException('Your payment is on its way.');
      await tester.tap(find.byKey(const Key('buy-pro')));
      await tester.pumpAndSettle();
      expect(find.text('Your payment is on its way.'), findsOneWidget);
      verifyNever(api.proRefreshCreate);
    });

    testWidgets('nothing to restore', (tester) async {
      await pump(tester, Routes.pro, known: pro());
      when(api.proRefreshCreate).thenAnswer((_) async => pro());
      await tester.scrollUntilVisible(find.text('Restore purchase'), 300);
      await tester.tap(find.text('Restore purchase'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 7));
      await tester.pump();
      expect(find.textContaining('no running snailog PRO'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('where there is no store, or it sells nothing', (tester) async {
      await pump(tester, Routes.pro, known: pro(), sells: false);
      expect(find.textContaining('from Google Play'), findsOneWidget);
      expect(find.text('Restore purchase'), findsNothing);
      await pump(tester, Routes.pro);
      when(api.proRetrieve).thenAnswer((_) async => pro());
      await tester.tap(find.text('See the prices'));
      await tester.pumpAndSettle();
      expect(find.text('Rp149.000'), findsOneWidget);
      store.selling = const [];
      await pump(tester, Routes.pro, known: pro());
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('fits small phones and large letters', (tester) async {
      for (final known in [pro(), pro(member: true, trial: true), pro(member: true, store: '')]) {
        for (final dark in [false, true]) {
          await pump(
            tester,
            Routes.pro,
            known: known,
            size: const Size(320, 5200),
            text: 2,
            dark: dark,
          );
          expect(tester.takeException(), isNull);
        }
      }
    });
  });

  group('PRO + Recording', () {
    testWidgets('is beside PRO, once it is sold', (tester) async {
      await pump(tester, Routes.pro, known: pro());
      expect(find.byKey(const Key('level-sound')), findsNothing);

      await pump(tester, Routes.pro, known: pro(soundOnSale: true));
      expect(find.text('Rp149.000'), findsOneWidget);
      await tester.tap(find.byKey(const Key('level-sound')));
      await tester.pumpAndSettle();
      expect(find.text('Rp219.000'), findsOneWidget);
      expect(find.text('Save 34%'), findsOneWidget);
      expect(find.text('Room for 500 hours'), findsOneWidget);
      expect(find.text('Sound in every plan'), findsOneWidget);
      expect(find.text('Nothing is lost'), findsOneWidget);
      await shot(tester, 'pro-sound');
      when(api.proRefreshCreate).thenAnswer((_) async => pro(member: true, sound: true));
      await tester.tap(find.byKey(const Key('buy-pro')));
      await tester.pumpAndSettle();
      expect(store.done, ['buy yearly with sound $me']);
      expect(find.text('PRO + Recording · Yearly'), findsOneWidget);
      expect(find.text('0 of 500 hours'), findsOneWidget);
      await shot(tester, 'pro-sound-member');
    });

    testWidgets('a member of PRO sees what else there is, and what they have counts', (
      tester,
    ) async {
      await pump(tester, Routes.pro, known: pro(member: true, soundOnSale: true));
      await shot(tester, 'pro-member-more');
      await tester.tap(find.byKey(const Key('see-sound')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('level-pro')), findsNothing);
      expect(find.textContaining('takes the place of your PRO'), findsOneWidget);
      // The server knows them as a member already; not of this yet.
      final answers = [
        pro(member: true, soundOnSale: true),
        pro(member: true, sound: true, soundOnSale: true),
      ];
      when(api.proRefreshCreate).thenAnswer((_) async => answers.removeAt(0));
      await tester.tap(find.byKey(const Key('plan-monthly')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('buy-pro')));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(answers, isEmpty);
      expect(find.textContaining('PRO + Recording · '), findsOneWidget);
    });

    testWidgets('fits small phones and large letters', (tester) async {
      for (final known in [
        pro(soundOnSale: true),
        pro(member: true, soundOnSale: true),
        pro(member: true, sound: true),
      ]) {
        await pump(
          tester,
          Routes.proSound,
          known: known,
          size: const Size(320, 6400),
          text: 2,
          dark: known.member,
        );
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('on the free plan', () {
    testWidgets('other colors can be looked at, and lead to PRO', (tester) async {
      await pump(
        tester,
        Routes.colors,
        known: pro(),
        kept: {'palette': 'sakura'},
        size: const Size(402, 874),
      );
      // Theirs once, from when they were a member.
      expect(container.read(paletteProvider).id, 'honey');
      expect(find.byType(ProBadge), findsNWidgets(6));
      await tester.tap(find.byKey(const Key('palette-ocean')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use Ocean with PRO'));
      await tester.pumpAndSettle();
      expect(find.byType(ProPage), findsOneWidget);
      expect(container.read(paletteProvider).id, 'honey');

      // A member again: what they had is back.
      when(api.proRetrieve).thenAnswer((_) async => pro(member: true));
      await container.read(proProvider.notifier).refresh();
      expect(container.read(paletteProvider).id, 'sakura');
    });

    testWidgets('a pack can be looked at, is free on its days, and theirs again with PRO', (
      tester,
    ) async {
      Future<void> look(String pack) async {
        final tile = find.byKey(Key('pack-$pack'));
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
      }

      Future<void> open() => pump(
        tester,
        Routes.washi,
        known: pro(),
        kept: {'pack': 'egypt'},
        size: const Size(402, 874),
      );

      today = DateTime(2026, 12, 20);
      await open();
      expect(container.read(packProvider).isEveryday, isTrue);
      expect(find.text('Free'), findsNWidgets(2));
      await look('new-year');
      await tester.tap(find.text('Use New Year with PRO'));
      await tester.pumpAndSettle();
      expect(find.byType(ProPage), findsOneWidget);

      today = DateTime(2026, 12, 31);
      await open();
      expect(find.text('until Jan 2'), findsOneWidget);
      expect(find.text('Free now'), findsNWidgets(2)); // among what's coming, and in its group
      when(api.proRetrieve).thenAnswer((_) async => pro(member: true));
      await container.read(proProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(container.read(packProvider).id, 'egypt');
      expect(find.text('Free now'), findsNothing);
      await look('new-year');
      await tester.tap(find.text('Use New Year'));
      await tester.pumpAndSettle();
      expect(container.read(packProvider).id, 'new-year');
      expect(find.text('In use'), findsOneWidget);
      expect(preferences.getString('pack'), 'new-year');
    });

    testWidgets('a mix leads to PRO too', (tester) async {
      await pump(tester, Routes.mixColors, known: pro(), size: const Size(402, 874));
      await tester.tap(find.text('Use my mix with PRO'));
      await tester.pumpAndSettle();
      expect(find.byType(ProPage), findsOneWidget);
    });

    testWidgets('other looks can be seen but not shared', (tester) async {
      await pump(
        tester,
        '/share',
        known: pro(),
        kept: {'share_look': 'night'},
        size: const Size(402, 874),
      );
      expect(container.read(shareLookProvider), ShareLook.washi);
      expect(find.text('Share it with PRO'), findsNothing);
      await tester.tap(find.byKey(const Key('look-polaroid')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Share'), findsNothing);
      await tester.tap(find.text('Use Washi instead'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Share'), findsOneWidget);
      await tester.tap(find.byKey(const Key('look-night')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share it with PRO'));
      await tester.pumpAndSettle();
      expect(find.byType(ProPage), findsOneWidget);
    });
  });

  testWidgets('not on sale or not known: nothing is held back, nothing is offered', (tester) async {
    for (final known in [null, pro(onSale: false)]) {
      await pump(tester, '/', known: known, kept: {'palette': 'sakura', 'share_look': 'night'});
      expect(find.byKey(const Key('pro')), findsNothing);
      expect(container.read(hasEverythingProvider), isTrue);
      expect(container.read(paletteProvider).id, 'sakura');
      expect(container.read(shareLookProvider), ShareLook.night);
    }
  });

  testWidgets('the account page leads to it', (tester) async {
    await pump(tester, '/', known: pro());
    await tester.tap(find.byKey(const Key('pro')));
    await tester.pumpAndSettle();
    expect(find.byType(ProPage), findsOneWidget);
  });

  testWidgets('what is known stays without a connection, until they sign out', (tester) async {
    await pump(tester, '/', known: pro(member: true));
    when(api.proRetrieve).thenThrow(DioException(requestOptions: RequestOptions()));
    final status = container.read(proProvider.notifier);
    await status.refresh();
    expect(container.read(proProvider)!.member, isTrue);
    status.forget();
    expect(container.read(proProvider), isNull);
    expect(preferences.getString('pro'), isNull);
  });

  testWidgets('the store is only opened again for who has bought something', (tester) async {
    await pump(tester, '/', known: pro());
    when(api.proRetrieve).thenAnswer((_) async => pro());
    await container.read(proProvider.notifier).refresh();
    expect(store.done, isEmpty);
    container.read(proProvider.notifier).storeUsed();
    await container.read(proProvider.notifier).refresh();
    expect(store.done, ['open $me']);
  });

  test('a trial in days', () {
    int days(PeriodUnit unit, int value) =>
        RevenueCatStore.daysOf(Period(unit, value, ''), DateTime(2027, 2, 1));
    expect(days(PeriodUnit.week, 1), 7);
    expect(days(PeriodUnit.day, 3), 3);
    expect(days(PeriodUnit.month, 1), 28);
    expect(RevenueCatStore.daysOf(null, DateTime(2027)), 0);
  });
}
