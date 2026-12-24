import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog/src/features/collection/application/collection_providers.dart';
import 'package:snailog/src/features/collection/presentation/tabs.dart';
import 'package:snailog/src/features/modules/application/modules_providers.dart';
import 'package:snailog/src/features/modules/hobbies.dart';
import 'package:snailog/src/features/modules/presentation/hobbies_settings_page.dart';
import 'package:snailog/src/features/modules/presentation/hobby_home_page.dart';
import 'package:snailog/src/features/modules/presentation/module_scope.dart';
import 'package:snailog/src/routing/router.dart';
import 'package:snailog/src/theme/app_theme.dart';
import 'package:snailog_api/api_v1.dart';

import 'support/fake_collection.dart';
import 'support/fake_modules.dart';

Future<void> pumpPhone(WidgetTester tester, Widget app) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => registerFallbackValue(const PatchedModuleUpdateRequest()));

  group('home', () {
    Future<void> pumpHome(WidgetTester tester, MockModulesClient api) => pumpPhone(
      tester,
      ProviderScope(
        overrides: [modulesApiProvider.overrideWithValue(api)],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: Routes.home, builder: (_, _) => const HobbyHomePage()),
              GoRoute(path: Routes.feed, builder: (_, _) => const Text('journaling feed')),
            ],
          ),
        ),
      ),
    );

    testWidgets('shows every hobby that is not hidden, with no tab bar', (tester) async {
      await pumpHome(tester, fakeModules(hidden: {'bonsai'}));
      for (final label in ['Journaling', 'Stop motion', 'Spot post', 'Fishing']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Bonsai'), findsNothing);
      expect(find.text('soon'), findsNWidgets(3));
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets('an open hobby opens its page; one coming soon says so', (tester) async {
      await pumpHome(tester, fakeModules());
      await tester.tap(find.text('Fishing'));
      await tester.pump();
      expect(find.text('Fishing is coming soon.'), findsOneWidget);

      await tester.tap(find.text('Journaling'));
      await tester.pumpAndSettle();
      expect(find.text('journaling feed'), findsOneWidget);
    });

    testWidgets('with every hobby hidden it points to settings', (tester) async {
      await pumpHome(
        tester,
        fakeModules(hidden: {'journaling', 'stop_motion', 'spot_post', 'bonsai', 'fishing'}),
      );
      expect(find.text('Every hobby is hidden'), findsOneWidget);
      expect(find.text('Choose hobbies'), findsOneWidget);
    });
  });

  testWidgets('settings switch a hobby off home and on again', (tester) async {
    final api = fakeModules();
    await pumpPhone(
      tester,
      ProviderScope(
        overrides: [modulesApiProvider.overrideWithValue(api)],
        child: MaterialApp(theme: AppTheme.light(), home: const HobbiesSettingsPage()),
      ),
    );
    final bonsai = find.widgetWithText(SwitchListTile, 'Bonsai');
    expect(tester.widget<SwitchListTile>(bonsai).value, isTrue);

    await tester.tap(bonsai);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(bonsai).value, isFalse);
    final sent =
        verify(
              () => api.modulesPartialUpdate(
                slug: 'bonsai',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as PatchedModuleUpdateRequest;
    expect(sent.hidden, isTrue);

    await tester.tap(bonsai);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(bonsai).value, isTrue);
  });

  testWidgets("a hobby's inventory uses its own name and shows only its items", (tester) async {
    final api = emptyCollection();
    await pumpPhone(
      tester,
      ProviderScope(
        overrides: [collectionApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: ModuleScope(hobby: hobbies[ModuleEnumValue.fishing]!, child: const InventoryTab()),
        ),
      ),
    );
    expect(find.text('Tackle'), findsOneWidget);
    expect(find.byTooltip('Add to tackle'), findsOneWidget);
    expect(find.byTooltip('All hobbies'), findsOneWidget);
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
