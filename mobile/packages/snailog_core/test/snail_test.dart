import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/controls.dart';

void main() {
  test('photos keep their shape, except very long ones', () {
    expect(printRatio(1.2), 1.2);
    expect(printRatio(3), 4 / 3); // a panorama
    expect(printRatio(0.4), 3 / 4); // a long screenshot
    expect(printRatio(null), 1);
  });

  testWidgets('filter tabs mark the chosen one and report taps', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => FilterTabs(
              labels: const ['All', 'Materials', 'Tools'],
              selected: selected,
              onSelected: (index) => setState(() => selected = index),
            ),
          ),
        ),
      ),
    );
    bool isSelected(String label) => tester
        .widget<Semantics>(
          find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate(
              (widget) => widget is Semantics && widget.properties.selected != null,
            ),
          ),
        )
        .properties
        .selected!;
    expect(isSelected('All'), isTrue);
    await tester.tap(find.text('Tools'));
    await tester.pump();
    expect(selected, 2);
    expect(isSelected('Tools'), isTrue);
    expect(isSelected('All'), isFalse);
  });
}
