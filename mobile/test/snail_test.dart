import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailstamp/src/theme/app_theme.dart';
import 'package:snailstamp/src/ui/snail.dart';

void main() {
  test('photos keep their shape, except very long ones', () {
    expect(printRatio(1.2), 1.2);
    expect(printRatio(3), 4 / 3); // a panorama
    expect(printRatio(0.4), 3 / 4); // a long screenshot
    expect(printRatio(null), 1);
  });

  testWidgets('the snail crawls to the chosen filter', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SnailFilter(
              labels: const ['All', 'Materials', 'Tools'],
              selected: selected,
              onSelected: (index) => setState(() => selected = index),
            ),
          ),
        ),
      ),
    );
    double snail() => tester.getCenter(find.byType(Snail)).dx;
    final start = snail();
    await tester.tap(find.text('Tools'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(snail(), greaterThan(start));
    await tester.pumpAndSettle();
    expect(snail(), closeTo(tester.getCenter(find.text('Tools')).dx, 1));
  });
}
