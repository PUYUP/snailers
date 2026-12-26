import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/drawer/drawer_item_page.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/author_page.dart';
import 'package:snailog_core/src/features/feed/presentation/share_page_sheet.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';

const _pen = {
  'id': 'pen',
  'name': 'Teal pen',
  'kind': 'durable',
  'sensitive': false,
  'thumbnail': null,
};

AuthorProfile _budi({int drawer = 1, String? webUrl}) => AuthorProfile.fromJson({
  'handle': 'budi',
  'name': 'Budi',
  'avatar': null,
  'bio': '',
  'creations': 2,
  'follower_count': 1,
  'following_count': 0,
  'is_following': false,
  'drawer': drawer,
  'drawer_tags': <Object>[],
  'favorites': <Object>[],
  'web_url': webUrl,
});

class _Actions extends Fake implements FeedActions {
  _Actions(this.onUpdate);

  final void Function(PatchedProfileRequest changes) onUpdate;

  @override
  Future<void> updateProfile(PatchedProfileRequest changes) async => onUpdate(changes);
}

void main() {
  late MockFeedClient api;

  setUp(() {
    api = fakeFeed();
    when(
      () => api.feedDrawerList(
        author: any(named: 'author'),
        tag: any(named: 'tag'),
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
      ),
    ).thenAnswer(
      (_) async =>
          PaginatedDrawerItemList(next: null, previous: null, results: [DrawerItem.fromJson(_pen)]),
    );
  });

  Future<void> open(WidgetTester tester, Widget page, {List<String>? shared}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          feedApiProvider.overrideWithValue(api),
          myProfileProvider.overrideWith((ref) async => profile()),
          if (shared != null)
            shareLinkProvider.overrideWithValue((url, from) async => shared.add(url)),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the drawer is a tab of a maker’s page, and their link can be shared', (
    tester,
  ) async {
    const url = 'https://snailog.test/journal/@budi';
    when(() => api.feedAuthorsRetrieve(handle: 'budi')).thenAnswer((_) async => _budi(webUrl: url));
    final shared = <String>[];
    await open(tester, const AuthorPage(handle: 'budi'), shared: shared);
    expect(find.text('Teal pen'), findsNothing);
    await tester.tap(find.textContaining('Drawer'));
    await tester.pumpAndSettle();
    expect(find.text('Teal pen'), findsOneWidget);
    await tester.tap(find.byTooltip('Share this profile'));
    await tester.pumpAndSettle();
    expect(shared, [url]);
  });

  testWidgets('without a drawer or a page on the web there’s nothing extra', (tester) async {
    when(() => api.feedAuthorsRetrieve(handle: 'budi')).thenAnswer((_) async => _budi(drawer: 0));
    await open(tester, const AuthorPage(handle: 'budi'));
    expect(find.textContaining('Drawer'), findsNothing);
    expect(find.byTooltip('Share this profile'), findsNothing);
  });

  testWidgets('something in a drawer can go on my wishlist', (tester) async {
    var wished = false;
    DrawerItemDetail pen() => DrawerItemDetail.fromJson({
      ..._pen,
      'description': 'Writes like butter',
      'tags': ['pens'],
      'author': {'handle': 'budi', 'name': 'Budi', 'avatar': null},
      'photos': <Object>[],
      'times_used': 12,
      'seen_on': <Object>[],
      'wished': wished,
      'mine': false,
      'share_url': null,
    });
    when(() => api.feedDrawerRetrieve(id: 'pen')).thenAnswer((_) async => pen());
    when(() => api.feedDrawerWishCreate(id: 'pen')).thenAnswer((_) async {
      wished = true;
      return pen();
    });
    await open(tester, const DrawerItemPage(itemId: 'pen'));
    expect(find.text('Writes like butter'), findsOneWidget);
    await tester.ensureVisible(find.text('I want one too'));
    await tester.tap(find.text('I want one too'));
    await tester.pumpAndSettle();
    expect(find.text('On your wishlist'), findsOneWidget);
  });

  testWidgets('the link is copied once the page is on, and offered until then', (tester) async {
    Future<void> tap({required bool on}) async {
      final me = Profile(
        handle: 'ana',
        name: 'Ana',
        bio: '',
        avatar: null,
        webPage: on,
        webUrl: 'https://snailog.test/journal/@ana',
      );
      await tester.pumpWidget(const SizedBox());
      await open(tester, Scaffold(body: CopyPageLinkButton(profile: me)));
      await tester.tap(find.byTooltip('Copy link to my profile'));
      await tester.pumpAndSettle();
    }

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    await tap(on: false);
    expect(find.text('Turn on'), findsOneWidget);
    await tap(on: true);
    expect(find.text('Link copied'), findsOneWidget);
  });

  testWidgets('my page on the web is off until I turn it on', (tester) async {
    const url = 'https://snailog.test/journal/@ana';
    var on = false;
    final shared = <String>[];
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myProfileProvider.overrideWith(
            (ref) async => Profile(
              handle: 'ana',
              name: 'Ana',
              bio: '',
              avatar: null,
              webPage: on,
              webUrl: url,
            ),
          ),
          feedActionsProvider.overrideWith(
            (ref) => _Actions((changes) {
              on = changes.webPage!;
              ref.invalidate(myProfileProvider);
            }),
          ),
          shareLinkProvider.overrideWithValue((url, from) async => shared.add(url)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SharePageButton()),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Share my profile'));
    await tester.pumpAndSettle();
    expect(find.text('Share link'), findsNothing);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share link'));
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(shared, [url]);
    expect(copied, url);
    expect(find.text('Copied'), findsOneWidget);
    await tester.tap(find.text('Turn off this page'));
    await tester.pumpAndSettle();
    expect(find.text('Turn on'), findsOneWidget);
  });
}
