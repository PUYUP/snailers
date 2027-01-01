import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show TimelineEntry;
import 'package:snailog_core/src/features/live/application/lasted.dart';
import 'package:snailog_core/src/features/live/application/span.dart';
import 'package:snailog_core/src/features/live/presentation/live_timeline.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/shots.dart';

/// The timeline of who is live: it goes along with the clock by itself.
void main() {
  // Before any page is there: letters that come later make it lay itself out once more.
  setUpAll(() => loadLetters(always: true));
  const width = 336.0; // in a card on a phone of 360
  DateTime ago(num minutes) =>
      DateTime.now().subtract(Duration(milliseconds: (minutes * 60000).round()));
  Span span(num from, num? to) => (
    began: ago(from).millisecondsSinceEpoch,
    ended: to == null ? null : ago(to).millisecondsSinceEpoch,
  );
  TimelineEntry entry(String id, num minutesAgo, {bool photo = true}) => TimelineEntry.fromJson({
    'id': id,
    'kind': 'update',
    'at': ago(minutesAgo).toIso8601String(),
    'note': photo ? '' : 'words',
    'image': photo ? 'https://x.test/1.jpg' : null,
    'thumbnail': null,
    'aspect_ratio': null,
    'video_ms': null,
    'video_heard': false,
    'video_going': false,
    'video_parts': const <int>[],
    'material_name': null,
    'material_kind': null,
    'part_name': null,
    'quantity': null,
  });

  Future<void> pump(
    WidgetTester tester,
    Lasted lasted, {
    List<TimelineEntry> entries = const [],
    num since = 70,
    double scale = 1,
  }) {
    tester.view
      ..devicePixelRatio = 3
      ..physicalSize = const Size(360, 170) * 3;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Material(
            child: Center(
              child: SizedBox(
                width: width,
                height: 130,
                child: LiveTimeline(
                  start: ago(since),
                  entries: entries,
                  selected: entries.isEmpty ? null : entries.length - 1,
                  running: true,
                  lasted: lasted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Rect at(WidgetTester tester, Finder finder) =>
      tester.getRect(finder).shift(-tester.getTopLeft(find.byType(LiveTimeline)));

  testWidgets('a long recording ends at now, and counts on', (tester) async {
    final entries = [entry('a', 62), entry('b', 9.5), entry('c', 6, photo: false), entry('d', 2.5)];
    await pump(tester, Lasted(sounds: [span(62.5, 30), span(28, null)]), entries: entries);
    await tester.pumpAndSettle();
    final band = at(tester, find.byKey(const Key('sound-band')));
    expect(band.right, closeTo(width * LiveTimeline.nowAt, 1));
    expect(band.left, lessThanOrEqualTo(0));
    // Without the pause of two minutes; a slow computer may be some seconds further.
    final count = find.textContaining(RegExp(r'^1:00:[345]\d$'));
    String counted() => tester.widget<Text>(count).data!;
    expect(at(tester, count).right, lessThan(width));
    final before = counted();
    await shot(tester, 'running-sound');

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1100)));
    await tester.pump(const Duration(seconds: 1));
    expect(counted().compareTo(before), isPositive);
    // Nothing moves in between: no frame until the next second.
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('pulled back it shows what was, and returns by itself', (tester) async {
    await pump(tester, Lasted(sounds: [span(60, null)]), entries: [entry('a', 20), entry('b', 2)]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(0)), findsNothing);
    final ruler = find.byType(LiveTimeline);
    for (var i = 0; i < 3; i++) {
      await tester.drag(ruler, const Offset(200, 0));
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey(0)), findsOneWidget);
    expect(at(tester, find.byKey(const ValueKey(0))).left, inInclusiveRange(0, width));
    await tester.pump(LiveTimeline.lookingBack);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(0)), findsNothing);
    expect(find.byKey(const ValueKey(1)), findsOneWidget);

    // Not past the beginning.
    await tester.drag(ruler, const Offset(5000, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('sound-band')), findsOneWidget);
    await tester.pump(LiveTimeline.lookingBack);
    await tester.pumpAndSettle();
  });

  testWidgets('with two phones each has its own count, in large letters too', (tester) async {
    final entries = [entry('v', 31), entry('b', 8), entry('c', 1)];
    await pump(
      tester,
      Lasted(
        videos: {
          'v': [span(31, null)],
        },
        sounds: [span(75, null)],
      ),
      entries: entries,
      since: 80,
      scale: 2,
    );
    await tester.pumpAndSettle();
    final video = find.textContaining(RegExp(r'^31:\d\d$'));
    final sound = find.textContaining(RegExp(r'^1:15:\d\d$'));
    expect(at(tester, sound).right, lessThan(width));
    expect(at(tester, video).bottom, lessThan(at(tester, sound).top + 4));
    await shot(tester, 'running-both');
  });

  testWidgets('without a recording there is nothing to count', (tester) async {
    await pump(tester, Lasted(sounds: [span(20, 5)]), entries: [entry('a', 3)]);
    await tester.pumpAndSettle();
    final band = at(tester, find.byKey(const Key('sound-band')));
    expect(band.right, closeTo(width * (LiveTimeline.nowAt - 5 / LiveTimeline.runningSpan), 1));
    expect(find.textContaining(':'), findsNothing);
  });
}
