import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart'
    show myProfileProvider;
import 'package:snailog_core/src/features/home/app_home_page.dart';
import 'package:snailog_core/src/features/home/home_providers.dart';
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog_core/src/features/store_talk/app_store.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'home_test.dart' show homePeek, unread;
import 'support/hobbies.dart';

class FakeStore implements AppStore {
  FakeStore({this.version, this.broken = false});

  int? version;
  bool broken;
  int updates = 0;
  int ratings = 0;

  @override
  Future<int?> newVersion() async => broken ? throw Exception('no Play') : version;

  @override
  Future<void> update() async {
    updates++;
    if (broken) throw Exception('no Play');
  }

  @override
  Future<void> askForRating() async {
    ratings++;
    if (broken) throw Exception('no Play');
  }
}

void main() {
  late SharedPreferences preferences;
  var creations = 1;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    creations = 1;
  });

  Future<ProviderContainer> pump(WidgetTester tester, AppStore? store) async {
    tester.view
      ..physicalSize = const Size(1206, 2622)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          preferencesProvider.overrideWithValue(preferences),
          appStoreProvider.overrideWithValue(store),
          notificationsApiProvider.overrideWithValue(unread(0)),
          homeProvider.overrideWith((ref) async => homePeek(creations: creations)),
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
        child: MaterialApp(theme: AppTheme.light(), home: const AppHomePage()),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(AppHomePage)));
  }

  Future<void> make(WidgetTester tester, ProviderContainer container, int count) async {
    creations = count;
    container.invalidate(homeProvider);
    await tester.pumpAndSettle();
  }

  group('a new version', () {
    testWidgets('is told about on home, and got with one tap', (tester) async {
      final store = FakeStore(version: 7);
      await pump(tester, store);
      expect(find.text('A new version is here'), findsOneWidget);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(store.updates, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says nothing when there is none, no shop, or no answer', (tester) async {
      for (final store in [FakeStore(), null, FakeStore(broken: true)]) {
        await pump(tester, store);
        expect(find.text('A new version is here'), findsNothing);
      }
    });

    testWidgets('put off stays away for a week, but not the one after it', (tester) async {
      final store = FakeStore(version: 7);
      await pump(tester, store);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.text('A new version is here'), findsNothing);

      await pump(tester, store);
      expect(find.text('A new version is here'), findsNothing);

      store.version = 8;
      await pump(tester, store);
      expect(find.text('A new version is here'), findsOneWidget);

      store.version = 7;
      await preferences.setInt('update_later_until', 0); // a week later
      await pump(tester, store);
      expect(find.text('A new version is here'), findsOneWidget);
    });

    testWidgets('that can’t be got says so, and can be tried again', (tester) async {
      final store = FakeStore(version: 7);
      await pump(tester, store);
      store.broken = true;
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Google Play didn’t answer'), findsOneWidget);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(store.updates, 2);
    });
  });

  group('a rating', () {
    testWidgets('is asked after the third creation, once', (tester) async {
      final store = FakeStore();
      final container = await pump(tester, store);
      await make(tester, container, 2);
      expect(store.ratings, 0);
      await make(tester, container, 3);
      expect(store.ratings, 1);
      await make(tester, container, 4);
      expect(store.ratings, 1);
    });

    testWidgets('is asked again months later', (tester) async {
      final store = FakeStore();
      final long = DateTime.now().subtract(const Duration(days: 121));
      await preferences.setInt('rating_asked_at', long.millisecondsSinceEpoch);
      creations = 9;
      final container = await pump(tester, store);
      expect(store.ratings, 0); // opening the app is no moment for it
      await make(tester, container, 9);
      await make(tester, container, 8); // nor taking one away
      expect(store.ratings, 0);
      await make(tester, container, 9);
      expect(store.ratings, 1);
    });

    testWidgets('that can’t be asked bothers nobody', (tester) async {
      final container = await pump(tester, FakeStore(broken: true));
      await make(tester, container, 3);
      expect(tester.takeException(), isNull);
    });
  });
}
