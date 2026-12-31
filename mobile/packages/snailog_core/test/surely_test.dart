import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/surely.dart';

import 'support/shots.dart';

void main() {
  setUpAll(loadLetters);

  /// Opens the question on a small phone; what's answered lands in the list.
  Future<List<bool>> ask(WidgetTester tester, {double text = 1, bool undo = false}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    final said = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => said.add(
              await surely(
                context,
                undo: undo,
                grave: !undo,
                title: tr('Delete this sticker?'),
                action: tr('Delete'),
                points: [
                  (Icons.auto_stories_outlined, tr('Pages it’s on stay as they are.')),
                  if (!undo) forGood,
                ],
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return said;
  }

  testWidgets('only the button that says so is a yes', (tester) async {
    final said = await ask(tester);
    expect(find.text('It can’t be brought back.'), findsOneWidget);
    expect(find.text('You can undo it right after.'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(160, 20)); // beside it
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(said, [false, false, true]);
  });

  testWidgets('with letters twice as large the buttons are still reached', (tester) async {
    final said = await ask(tester, text: 2, undo: true);
    expect(tester.takeException(), isNull);
    expect(find.text('You can undo it right after.'), findsOneWidget);
    await tester.ensureVisible(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(said, [true]);
  });
}
