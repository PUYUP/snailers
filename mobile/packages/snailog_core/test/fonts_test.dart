import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/features/canvas/fonts.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

void main() {
  testWidgets('a font that was fetched is found among the letters of the app', (tester) async {
    // There's no internet here.
    expect(await tester.runAsync(() => fetchFont('Patrick Hand')), isFalse);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Material(
          child: Column(
            children: [
              for (final font in ['Patrick Hand', 'Caveat'])
                Text(font, style: fontStyle(font).copyWith(fontSize: 20, color: Colors.black)),
            ],
          ),
        ),
      ),
    );
    String? shown(String font) => tester
        .widget<RichText>(find.descendant(of: find.text(font), matching: find.byType(RichText)))
        .text
        .style!
        .fontFamily;
    // Not one of a package, where the letters of the app are.
    expect(shown('Patrick Hand'), 'PatrickHand_regular');
    expect(shown('Caveat'), 'packages/snailog_core/Caveat');
    expect(fontIsHere('Patrick Hand'), isFalse);
    expect(fontIsHere('Caveat'), isTrue);
  });
}
