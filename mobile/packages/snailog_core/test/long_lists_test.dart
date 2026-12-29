import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailog_core/src/features/collection/presentation/designs.dart';
import 'package:snailog_core/src/features/collection/presentation/material_picker.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/tags.dart';
import 'package:snailog_core/src/features/safety/safety_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/in_parts.dart';
import 'package:snailog_core/src/ui/search_box.dart';

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';

/// Someone with hundreds of everything: a part at a time, and found by name.
void main() {
  Future<void> pump(WidgetTester tester, Widget page, {List<Override> overrides = const []}) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: overrides,
        child: MaterialApp(theme: AppTheme.light(), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String words) async {
    await tester.enterText(find.byType(TextField), words);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  group('rows in the middle of a page', () {
    Future<void> rows(WidgetTester tester, int count, {int atLeast = 0}) => pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: InParts(
            count: count,
            first: 5,
            more: 10,
            atLeast: atLeast,
            builder: (_, shown) =>
                Column(children: [for (var n = 1; n <= shown; n++) Text('row $n')]),
          ),
        ),
      ),
    );
    final all = find.textContaining(RegExp(r'^row \d+$'));

    testWidgets('the first, and more on asking', (tester) async {
      await rows(tester, 300);
      expect(all, findsNWidgets(5));
      await tester.tap(find.text('Show more (295)'));
      await tester.pump();
      expect(all, findsNWidgets(15));
      expect(find.text('Show more (285)'), findsOneWidget);
    });

    testWidgets('no button for the last two or three', (tester) async {
      await rows(tester, 8);
      expect(all, findsNWidgets(8));
      expect(find.byType(TextButton), findsNothing);
      await rows(tester, 0);
      expect(all, findsNothing);
    });

    testWidgets('the one they came for is among them', (tester) async {
      await rows(tester, 300, atLeast: 120);
      expect(find.text('row 120'), findsOneWidget);
      expect(find.text('Show more (180)'), findsOneWidget);
    });
  });

  testWidgets('what’s typed is looked for a moment later, without the spaces', (tester) async {
    final looked = <String>[];
    await pump(
      tester,
      Scaffold(
        body: SearchBox(hint: 'Search', onChanged: looked.add),
      ),
    );
    for (final typed in [' w', ' wa', ' was', ' washi ']) {
      await tester.enterText(find.byType(TextField), typed);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(looked, isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    expect(looked, ['washi']);
    // The button of the keyboard doesn't wait, and says nothing twice.
    await tester.testTextInput.receiveAction(TextInputAction.search);
    expect(looked, ['washi']);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(looked, ['washi', '']);
    expect(find.byTooltip('Clear search'), findsNothing);
    // Left before the moment had passed.
    await tester.enterText(find.byType(TextField), 'pen');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(looked, hasLength(2));
  });

  testWidgets('a set of two hundred stickers: ten to tap, the others by name', (tester) async {
    final designs = [
      for (var n = 0; n < 200; n++)
        ItemPart.fromJson(partJson(id: 'part-$n', name: 'Cat $n', quantity: n == 3 ? 0 : n + 1)),
    ];
    String? chosen;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: DesignChips(
            designs: designs,
            chosen: chosen,
            onChosen: (part) => setState(() => chosen = part.id),
          ),
        ),
      ),
    );
    expect(find.byType(ChoiceChip), findsNWidgets(10));
    await tester.tap(find.text('Cat 3 · 0')); // none left of that one
    await tester.pumpAndSettle();
    expect(chosen, isNull);
    await tester.tap(find.text('Show more (190)'));
    await tester.pumpAndSettle();
    await search(tester, 'cat 177');
    await tester.tap(find.text('Cat 177'));
    await tester.pumpAndSettle();
    expect(chosen, 'part-177');
    expect(find.text('Cat 177 · 178'), findsOneWidget); // now it's on the page too
    expect(find.text('Show more (189)'), findsOneWidget);
  });

  testWidgets('three hundred materials to pick from', (tester) async {
    final api = emptyCollection();
    final asked = <String?>[];
    final all = [
      for (var n = 0; n < 300; n++)
        itemJson(id: 'item-$n', name: 'Washi $n', parts: [partJson(quantity: 2)]),
    ];
    when(
      () => api.collectionItemsList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        module: any(named: 'module'),
        kind: any(named: 'kind'),
        inventory: true,
        usable: true,
        status: any(named: 'status'),
        wishlist: any(named: 'wishlist'),
        low: any(named: 'low'),
        retired: any(named: 'retired'),
        archived: any(named: 'archived'),
        draft: any(named: 'draft'),
        tag: any(named: 'tag'),
        q: any(named: 'q'),
      ),
    ).thenAnswer((call) async {
      final names = call.namedArguments;
      asked.add(names[#cursor] as String?);
      final wanted = names[#q] as String? ?? '';
      final found = [
        for (final one in all)
          if ('${one['name']}'.toLowerCase().contains(wanted.toLowerCase())) one,
      ];
      final from = int.parse(names[#cursor] as String? ?? '0');
      final size = names[#pageSize]! as int;
      return PaginatedItemList(
        next: from + size < found.length ? '${from + size}' : null,
        previous: null,
        results: [for (final one in found.skip(from).take(size)) Item.fromJson(one)],
      );
    });
    Item? picked;
    await pump(
      tester,
      Scaffold(
        body: MaterialPickerList(onPicked: (item) => picked = item, excludeId: 'item-1'),
      ),
      overrides: [collectionApiProvider.overrideWithValue(api)],
    );
    expect(find.text('Washi 0'), findsOneWidget);
    expect(find.text('Washi 1'), findsNothing); // not of itself
    expect(asked, [null]);
    // On the way down the next ones come by themselves.
    await tester.scrollUntilVisible(
      find.text('Washi 130'),
      1200,
      scrollable: find.byType(Scrollable).last,
      maxScrolls: 60,
    );
    expect(asked.length, greaterThan(1));
    expect(asked.length, lessThan(300 ~/ 20));
    await search(tester, 'washi 277');
    await tester.tap(find.text('Washi 277'));
    expect(picked?.id, 'item-277');
  });

  testWidgets('hundreds of hashtags followed: a part at a time, and by name', (tester) async {
    final api = fakeFeed();
    final all = [
      for (var n = 0; n < 230; n++)
        FeedTag(name: 'tag$n', people: 1, posts: 2, followers: 3, following: true),
    ];
    final asked = <(String?, int?)>[];
    when(
      () => api.feedTagsList(
        mine: true,
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
      ),
    ).thenAnswer((call) async {
      final wanted = call.namedArguments[#q] as String?;
      asked.add((wanted, call.namedArguments[#offset] as int?));
      return askedPart(all.where((tag) => tag.name.contains(wanted ?? '')), call);
    });
    await pump(
      tester,
      const FollowedTagsPage(),
      overrides: [feedApiProvider.overrideWithValue(api)],
    );
    expect(find.text('#tag0'), findsOneWidget);
    expect(asked, hasLength(1));
    await tester.scrollUntilVisible(
      find.text('#tag229'),
      2000,
      scrollable: find.byType(Scrollable).last,
    );
    expect(asked.last.$2, greaterThan(100));
    await search(tester, '#tag22');
    expect(asked.last.$1, 'tag22');
    expect(find.text('#tag22'), findsNWidgets(2)); // the field, and the row
    expect(find.text('#tag220'), findsOneWidget);
    expect(find.text('#tag0'), findsNothing);
    await search(tester, 'nobody');
    expect(find.text('Nothing matches'), findsOneWidget);
  });

  testWidgets('someone who blocked many finds one by name, and lets them back', (tester) async {
    final api = fakeFeed();
    var all = [
      for (var n = 0; n < 120; n++) Author(handle: 'maker$n', name: 'Maker $n', avatar: null),
    ];
    when(
      () => api.feedAuthorsBlockedList(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
      ),
    ).thenAnswer((call) async {
      final wanted = call.namedArguments[#q] as String? ?? '';
      return askedPart(
        all.where((one) => one.name.toLowerCase().contains(wanted.toLowerCase())),
        call,
      );
    });
    when(() => api.feedAuthorsBlockDestroy(handle: 'maker99')).thenAnswer((_) async {
      all = [
        for (final one in all)
          if (one.handle != 'maker99') one,
      ];
    });
    await pump(tester, const SafetyPage(), overrides: [feedApiProvider.overrideWithValue(api)]);
    expect(find.text('Maker 0'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'maker 99');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    // The field they're typing in stays the same one.
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, 'maker 99');
    expect(find.text('Maker 0'), findsNothing);
    await tester.tap(find.text('Unblock'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    await search(tester, '');
    expect(find.text('Maker 0'), findsOneWidget);
    expect(all, hasLength(119));
  });

  group('something that can’t be loaded', () {
    DioException offline() =>
        DioException.connectionError(requestOptions: RequestOptions(), reason: 'offline');

    testWidgets('is asked again by itself once there may be a connection', (tester) async {
      var asked = 0;
      Object error = offline();
      late StateSetter again;
      await pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            again = setState;
            return Scaffold(
              body: AsyncSection<int>(
                value: AsyncError(error, StackTrace.empty),
                onRetry: () {
                  asked++;
                  again(() => error = offline());
                },
                builder: (_) => const Text('there'),
              ),
            );
          },
        ),
      );
      expect(find.text('Couldn\'t load this'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(asked, 1);
      // Then less often.
      await tester.pump(const Duration(seconds: 5));
      expect(asked, 1);
      await tester.pump(const Duration(seconds: 4));
      expect(asked, 2);
      await tester.tap(find.text('Try again'));
      expect(asked, 3);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is not, when asking again won’t help', (tester) async {
      var asked = 0;
      final gone = DioException.badResponse(
        statusCode: 404,
        requestOptions: RequestOptions(),
        response: Response(requestOptions: RequestOptions(), statusCode: 404),
      );
      await pump(
        tester,
        Scaffold(
          body: CouldNotLoad(error: gone, onRetry: () => asked++),
        ),
      );
      expect(find.text('This item no longer exists.'), findsOneWidget);
      await tester.pump(const Duration(minutes: 5));
      expect(asked, 0);
    });

    testWidgets('leaves what was there before', (tester) async {
      final failed = AsyncError<int>(
        offline(),
        StackTrace.empty,
        // ignore: invalid_use_of_internal_member
      ).copyWithPrevious(const AsyncData(7));
      await pump(
        tester,
        Scaffold(
          body: AsyncSection<int>(
            value: failed,
            onRetry: () {},
            builder: (rows) => Text('$rows rows'),
          ),
        ),
      );
      expect(find.text('7 rows'), findsOneWidget);
    });
  });
}
