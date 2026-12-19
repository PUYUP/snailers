import 'package:material_ui/material_ui.dart';

/// "Cream paper, snail-shell red": warm paper, blue-black ink, handwritten titles (Caveat)
/// over round, playful text (Grandstander). Photos look like prints laid on the page.
abstract final class AppTheme {
  static const handwriting = 'Caveat';
  static const _accent = Color(0xFFB83F25);

  /// The card behind an item without a photo, and photo prints' borders.
  static const print = Color(0xFFFFFFFF);

  static ThemeData light() => _build(
    const _Palette(
      brightness: Brightness.light,
      paper: Color(0xFFF3EBDD),
      card: Color(0xFFFFFDF8),
      ink: Color(0xFF1F2A44),
      graphite: Color(0xFF4A5470),
      rule: Color(0xFFD5C6AB),
      accent: _accent,
      onAccent: Color(0xFFFFFFFF),
      highlight: Color(0xFFF6DDD3),
      error: Color(0xFF9B1C3A),
    ),
  );

  static ThemeData dark() => _build(
    const _Palette(
      brightness: Brightness.dark,
      paper: Color(0xFF1B2030),
      card: Color(0xFF262D40),
      ink: Color(0xFFF3EBDD),
      graphite: Color(0xFFB9B5AB),
      rule: Color(0xFF454D63),
      accent: Color(0xFFEE8367),
      onAccent: Color(0xFF1B2030),
      highlight: Color(0xFF4A3038),
      error: Color(0xFFFF9DAE),
    ),
  );

  static ThemeData _build(_Palette p) {
    final scheme = ColorScheme.fromSeed(seedColor: _accent, brightness: p.brightness).copyWith(
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.accent,
      onSecondary: p.onAccent,
      secondaryContainer: p.highlight,
      onSecondaryContainer: p.accent,
      surface: p.paper,
      surfaceContainerLow: p.card,
      onSurface: p.ink,
      onSurfaceVariant: p.graphite,
      outline: p.rule,
      outlineVariant: p.rule,
      error: p.error,
    );
    final base = ThemeData(
      colorScheme: scheme,
      brightness: p.brightness,
      fontFamily: 'Grandstander',
    );
    final text = base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink);
    TextStyle? hand(TextStyle? style, double size) => style?.copyWith(
      fontFamily: handwriting,
      fontSize: size,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      height: 1.05,
    );
    OutlineInputBorder field(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color, width: 2),
    );

    return base.copyWith(
      scaffoldBackgroundColor: p.paper,
      textTheme: text.copyWith(
        displaySmall: hand(text.displaySmall, 58),
        headlineMedium: hand(text.headlineMedium, 44),
        titleLarge: hand(text.titleLarge, 32),
        titleMedium: text.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
        bodyLarge: text.bodyLarge?.copyWith(height: 1.45, letterSpacing: 0),
        bodyMedium: text.bodyMedium?.copyWith(height: 1.4, letterSpacing: 0),
        bodySmall: text.bodySmall?.copyWith(fontSize: 13, letterSpacing: 0),
        labelSmall: text.labelSmall?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          color: p.graphite,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.paper,
        foregroundColor: p.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        labelStyle: TextStyle(color: p.graphite),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.error) ? p.error : p.graphite,
            fontWeight: FontWeight.w700,
          ),
        ),
        hintStyle: TextStyle(color: p.graphite),
        suffixIconColor: p.graphite,
        border: field(p.rule),
        enabledBorder: field(p.rule),
        focusedBorder: field(p.ink),
        errorBorder: field(p.error),
        focusedErrorBorder: field(p.error),
        errorStyle: TextStyle(color: p.error),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
          disabledBackgroundColor: p.rule,
          disabledForegroundColor: p.graphite,
          minimumSize: const Size.fromHeight(54),
          shape: const StadiumBorder(),
          textStyle: text.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w800),
          elevation: 0,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          textStyle: text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: p.ink)),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
      dividerTheme: DividerThemeData(color: p.rule, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.ink,
        contentTextStyle: text.bodyMedium?.copyWith(color: p.paper),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        elevation: 0,
      ),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.zero),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.highlight,
        elevation: 0,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected) ? p.accent : p.graphite,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? text.bodySmall?.copyWith(
                  fontSize: 13,
                  letterSpacing: 0,
                  color: p.ink,
                  fontWeight: FontWeight.w800,
                )
              : text.bodySmall?.copyWith(
                  fontSize: 13,
                  letterSpacing: 0,
                  color: p.graphite,
                  fontWeight: FontWeight.w500,
                ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        elevation: 3,
        shape: const StadiumBorder(),
        extendedTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.paper,
        selectedColor: p.ink,
        disabledColor: p.paper,
        labelStyle: text.bodyMedium?.copyWith(color: p.ink),
        secondaryLabelStyle: text.bodyMedium?.copyWith(color: p.paper),
        side: BorderSide(color: p.rule),
        shape: const StadiumBorder(),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: p.paper,
          foregroundColor: p.ink,
          selectedBackgroundColor: p.ink,
          selectedForegroundColor: p.paper,
          side: BorderSide(color: p.rule),
          textStyle: text.bodyMedium,
        ),
        selectedIcon: const SizedBox.shrink(),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          side: BorderSide(color: p.rule),
          minimumSize: const Size.fromHeight(48),
          shape: const StadiumBorder(),
          textStyle: text.titleMedium?.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.paper,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: p.rule,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.paper,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.paper,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: p.rule),
        ),
        elevation: 0,
      ),
    );
  }
}

class _Palette {
  const _Palette({
    required this.brightness,
    required this.paper,
    required this.card,
    required this.ink,
    required this.graphite,
    required this.rule,
    required this.accent,
    required this.onAccent,
    required this.highlight,
    required this.error,
  });

  final Brightness brightness;
  final Color paper;
  final Color card;
  final Color ink;
  final Color graphite;
  final Color rule;
  final Color accent;
  final Color onAccent;

  /// Behind the current tab.
  final Color highlight;
  final Color error;
}
