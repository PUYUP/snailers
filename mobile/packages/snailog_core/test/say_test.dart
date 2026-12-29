import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/say.dart';

void main() {
  late BuildContext page;
  late BuildContext sheet;
  late void Function(String) voice;

  Future<void> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2280)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              page = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
  }

  Future<void> openSheet(WidgetTester tester) async {
    showModalBottomSheet<void>(
      context: page,
      isScrollControlled: true,
      builder: (context) {
        sheet = context;
        voice = voiceOf(context);
        return const SizedBox(height: 700, width: double.infinity);
      },
    ).ignore();
    await tester.pumpAndSettle();
  }

  testWidgets('on a page it’s said at the bottom, the last thing only', (tester) async {
    await open(tester);
    say(page, 'One');
    say(page, 'Two');
    await tester.pumpAndSettle();
    expect(find.text('One'), findsNothing);
    expect(find.text('Two').hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('over a sheet it’s said at the top, where the sheet doesn’t hide it', (tester) async {
    await open(tester);
    await openSheet(tester);
    say(sheet, 'That didn’t work');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SnackBar), findsNothing);
    final note = find.text('That didn’t work');
    expect(note.hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(note).dy, lessThan(120));
    // Tapped away; the sheet stays.
    await tester.tap(note);
    await tester.pumpAndSettle();
    expect(note, findsNothing);
    expect(sheet.mounted, isTrue);
    // Or it goes by itself.
    say(sheet, 'Once more');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Once more'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Once more'), findsNothing);
  });

  testWidgets('what’s known only after the sheet was closed is said on the page', (tester) async {
    await open(tester);
    await openSheet(tester);
    Navigator.pop(sheet);
    await tester.pumpAndSettle();
    voice('Not kept');
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Not kept').hitTestable(), findsOneWidget);
  });
}
