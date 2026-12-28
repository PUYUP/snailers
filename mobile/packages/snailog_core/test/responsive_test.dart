import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/snailog_core.dart' show hobbyProvider;
import 'package:snailog_core/src/features/feed/application/feed_providers.dart'
    show myProfileProvider;
import 'package:snailog_core/src/features/home/app_home_page.dart';
import 'package:snailog_core/src/features/home/home_providers.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/responsive.dart';
import 'package:snailog_core/src/ui/washi.dart';

import 'support/hobbies.dart';

const phone = Size(402, 874);
const tablet = Size(1194, 834); // an 11-inch tablet on its side

void setScreen(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('wide screens get side margins; phones keep theirs', (tester) async {
    late BuildContext context;
    setScreen(tester, tablet);
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    const base = EdgeInsets.fromLTRB(24, 8, 24, 48);
    final wide = readable(context, base);
    expect(wide.left + wide.right + readableWidth, closeTo(tablet.width, 0.01));
    expect((wide.top, wide.bottom), (8, 48));
    expect(readable(context, base, width: phone.width), base);
  });

  testWidgets('on a tablet the papers of home are one column in the middle', (tester) async {
    setScreen(tester, tablet);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          homeProvider.overrideWith((ref) async => throw Exception('not here either')),
          myProfileProvider.overrideWith((ref) async => throw Exception('not here')),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const AppHomePage()),
      ),
    );
    await tester.pumpAndSettle();
    for (final paper in tester.widgetList<TapedPaper>(find.byType(TapedPaper)).take(2)) {
      final box = tester.getRect(find.byWidget(paper));
      expect(box.width, 640 - 44);
      expect(box.center.dx, closeTo(tablet.width / 2, 0.01));
    }
  });
}
