import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/makers_to_follow.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';

void main() {
  testWidgets('makers can be followed from the row, and stay in it', (tester) async {
    final api = fakeFeed();
    when(() => api.feedAuthorsSuggestedList(module: any(named: 'module'))).thenAnswer(
      (_) async => const [
        SuggestedAuthor(
          handle: 'nala',
          name: 'Nala',
          avatar: null,
          photos: ['https://x.test/1.jpg'],
          creations: 8,
          lives: 6,
        ),
        SuggestedAuthor(
          handle: 'mei',
          name: 'Mei',
          avatar: null,
          photos: [],
          creations: 1,
          lives: 0,
        ),
      ],
    );
    when(() => api.feedAuthorsFollowCreate(handle: 'nala')).thenAnswer(
      (_) async => AuthorProfile.fromJson(const {
        'pages': 0,
        'drawer': 0,
        'made': 0,
        'drawer_tags': <Object>[],
        'favorites': <Object>[],
        'web_url': null,
        'handle': 'nala',
        'name': '',
        'avatar': null,
        'bio': '',
        'creations': 1,
        'follower_count': 1,
        'following_count': 1,
        'is_following': true,
        'live_bell': false,
        'mine': false,
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [feedApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: ListView(children: const [MakersToFollow()])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Live 6 times this month'), findsOneWidget);
    expect(find.text('1 new page this month'), findsOneWidget);

    await tester.tap(find.text('Follow').first);
    await tester.pumpAndSettle();
    verify(() => api.feedAuthorsFollowCreate(handle: 'nala')).called(1);
    expect(find.text('Following'), findsOneWidget);
    expect(find.text('Nala'), findsOneWidget);
  });
}
