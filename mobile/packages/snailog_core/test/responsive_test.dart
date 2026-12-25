import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/snailog_core.dart' show hobbyProvider;
import 'package:snailog_core/src/features/home/app_home_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/responsive.dart';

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

  testWidgets("on a tablet the home grid's parts fit in one row under the feed", (tester) async {
    setScreen(tester, tablet);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hobbyProvider.overrideWithValue(journalApp)],
        child: MaterialApp(theme: AppTheme.light(), home: const AppHomePage()),
      ),
    );
    await tester.pumpAndSettle();
    final rows = {
      for (final label in [
        'Materials',
        'Tools',
        'Live',
        'My creations',
        'Notifications',
        'Account',
      ])
        tester.getTopLeft(find.text(label)).dy,
    };
    expect(rows, hasLength(1));
    expect(tester.getTopLeft(find.text('Feed')).dy, lessThan(rows.single));
  });
}
