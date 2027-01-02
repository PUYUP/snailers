import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/snailog_core.dart' show hobbyProvider;
import 'package:snailog_core/src/app.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/auth/data/auth_repository.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/drawer/drawer_item_page.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/author_page.dart';
import 'package:snailog_core/src/features/home/app_home_page.dart';
import 'package:snailog_core/src/features/live/presentation/creation_detail.dart';
import 'package:snailog_core/src/features/people/people_providers.dart' show peopleApiProvider;
import 'package:snailog_core/src/features/shared_links/shared_links.dart';
import 'package:snailog_api/api_v1.dart';

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/fake_people.dart';
import 'support/fake_server.dart';
import 'support/hobbies.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

const _site = 'https://snailog.com/journal';
const _id = '01900000-0000-7000-8000-0000000000b1';

DioException _missing() {
  final request = RequestOptions(path: '/');
  return DioException.badResponse(
    statusCode: 404,
    requestOptions: request,
    response: Response(requestOptions: request, statusCode: 404),
  );
}

void main() {
  late MockFeedClient api;
  late _MockAuthRepository repository;

  setUp(() {
    api = fakeFeed();
    repository = _MockAuthRepository();
    when(() => repository.hasSession()).thenAnswer((_) async => true);
    when(() => api.feedAuthorsRetrieve(handle: any(named: 'handle')))
        .thenAnswer((_) async => throw _missing());
    when(() => api.feedRetrieve(id: any(named: 'id'))).thenAnswer((_) async => throw _missing());
    when(() => api.feedDrawerRetrieve(id: any(named: 'id')))
        .thenAnswer((_) async => throw _missing());
  });

  Future<void> pumpApp(WidgetTester tester, {String openedWith = '/'}) async {
    tester.view
      ..physicalSize = const Size(1206, 2622)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(repository),
          hobbyProvider.overrideWithValue(journalApp),
          collectionApiProvider.overrideWithValue(emptyCollection()),
          feedApiProvider.overrideWithValue(api),
          peopleApiProvider.overrideWithValue(PeopleThere(FakeServer()).client),
          myProfileProvider.overrideWith((ref) async => profile()),
          sharedLinksProvider.overrideWith((ref) {
            final links = SharedLinks(openedWith: openedWith);
            ref.onDispose(links.dispose);
            return links;
          }),
        ],
        child: const SnailogApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('only what people share leads into the app', () {
    expect(sharedRoute(Uri.parse('$_site/@Maya.Makes')), '/authors/maya.makes');
    expect(sharedRoute(Uri.parse('$_site/@maya/')), '/authors/maya');
    expect(sharedRoute(Uri.parse('$_site/p/$_id')), '/shared/$_id');
    for (final other in ['/', '', '/feed', 'https://snailog.com/help/', '$_site/@']) {
      expect(sharedRoute(Uri.parse(other)), isNull, reason: other);
    }
  });

  testWidgets('a link that starts the app opens on top of home', (tester) async {
    await pumpApp(tester, openedWith: '$_site/@budi');
    expect(find.byType(AuthorPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(AppHomePage), findsOneWidget);
    expect(find.byType(AuthorPage), findsNothing);
  });

  testWidgets('it waits until someone has signed in', (tester) async {
    when(() => repository.hasSession()).thenAnswer((_) async => false);
    when(
      () => repository.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => const SignedIn());
    await pumpApp(tester, openedWith: '$_site/@budi');
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'a@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'Sn4il-stamp-pw!');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthorPage), findsOneWidget);
  });

  testWidgets('a link while the app runs finds a creation, a tool or nothing', (tester) async {
    await pumpApp(tester);
    await tester.binding.handlePushRoute('$_site/p/gone');
    await tester.pumpAndSettle();
    expect(find.text('Not here anymore'), findsOneWidget);

    when(() => api.feedRetrieve(id: _id))
        .thenAnswer((_) async => FeedItem.fromJson(feedItemJson()));
    await tester.binding.handlePushRoute('$_site/p/$_id/');
    await tester.pumpAndSettle();
    expect(find.byType(CreationDetail), findsOneWidget);

    // Its own page then says what it couldn't load; here it only matters which page.
    var asked = 0;
    when(() => api.feedDrawerRetrieve(id: 'tool'))
        .thenAnswer((_) async => asked++ == 0 ? _FakeDrawerItem() : throw _missing());
    await tester.binding.handlePushRoute('$_site/p/tool');
    await tester.pumpAndSettle();
    expect(find.byType(DrawerItemPage), findsOneWidget);
  });
}

class _FakeDrawerItem extends Fake implements DrawerItemDetail {}
