import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/tabs.dart';
import 'package:snailog_core/src/features/home/app_home_page.dart';
import 'package:snailog_core/src/features/modules/presentation/module_scope.dart';
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_collection.dart';
import 'support/hobbies.dart';

class MockNotificationsClient extends Mock implements NotificationsClient {}

MockNotificationsClient unread(int count) {
  final api = MockNotificationsClient();
  when(api.notificationsUnreadCountRetrieve)
      .thenAnswer((_) async => UnreadCount.fromJson({'count': count, 'modules': <Object>[]}));
  return api;
}

Future<void> pumpHome(WidgetTester tester, Hobby hobby, {int unreadCount = 0}) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        hobbyProvider.overrideWithValue(hobby),
        notificationsApiProvider.overrideWithValue(unread(unreadCount)),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: GoRouter(
          routes: [
            GoRoute(path: Routes.home, builder: (_, _) => const AppHomePage()),
            for (final path in [
              Routes.feed,
              Routes.materials,
              Routes.tools,
              Routes.live,
              Routes.me,
            ])
              GoRoute(path: path, builder: (_, _) => Text('page $path')),
            GoRoute(path: '/notifications', builder: (_, _) => const Text('inbox')),
            GoRoute(path: Routes.profile, builder: (_, _) => const Text('account')),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets("home is a grid of the app's parts, named for its hobby, no tab bar", (tester) async {
    await pumpHome(tester, journalApp);
    expect(find.text('snailog journal'), findsOneWidget);
    for (final label in [
      'Feed',
      'Materials',
      'Tools',
      'Live',
      'My creations',
      'Notifications',
      'Account',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.text('page /tools'), findsOneWidget);
  });

  testWidgets('each app names its parts in its own words', (tester) async {
    await pumpHome(tester, catchApp);
    expect(find.text('snailog catch'), findsOneWidget);
    expect(find.text('Tackle'), findsOneWidget);
    expect(find.text('Bait'), findsOneWidget);
    expect(find.text('Tools'), findsNothing);
  });

  testWidgets('the Notifications box shows how many are unread', (tester) async {
    await pumpHome(tester, journalApp, unreadCount: 3);
    expect(find.text('3'), findsOneWidget);
    expect(find.bySemanticsLabel('Notifications, 3 unread'), findsOneWidget);
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('inbox'), findsOneWidget);
  });

  testWidgets("a section shows only the app's hobby, in its words", (tester) async {
    final api = emptyCollection();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [collectionApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ModuleScope(
            hobby: catchApp,
            child: GearTab(kind: KindEnum.durable),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tackle'), findsOneWidget);
    expect(find.byTooltip('Home'), findsOneWidget);
    final modules = verify(
      () => api.collectionItemsList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        module: captureAny(named: 'module'),
        kind: any(named: 'kind'),
        inventory: any(named: 'inventory'),
        status: any(named: 'status'),
        retired: any(named: 'retired'),
        archived: any(named: 'archived'),
        draft: any(named: 'draft'),
        tag: any(named: 'tag'),
        q: any(named: 'q'),
      ),
    ).captured;
    expect(modules, isNotEmpty);
    expect(modules.every((m) => m == CollectionItemsListModule.fishing), isTrue);
  });
}
