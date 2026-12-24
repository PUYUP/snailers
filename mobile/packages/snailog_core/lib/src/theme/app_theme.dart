import 'package:material_ui/material_ui.dart';

/// Plain and familiar, for every age: the system font at comfortable sizes, a calm blue
/// top bar, light grey pages with white cards, and dark text with strong contrast.
abstract final class AppTheme {
  static const _blue = Color(0xFF2B5797);

  /// The card behind an item without a photo.
  static const print = Color(0xFFFFFFFF);

  static ThemeData light() => _build(
    const _Palette(
      brightness: Brightness.light,
      paper: Color(0xFFECEFF3),
      card: Color(0xFFFFFFFF),
      ink: Color(0xFF1C2230),
      graphite: Color(0xFF545C69),
      rule: Color(0xFFD3D8E0),
      accent: _blue,
      onAccent: Color(0xFFFFFFFF),
      bar: _blue,
      onBar: Color(0xFFFFFFFF),
      highlight: Color(0xFFDCE5F2),
      error: Color(0xFFC62828),
    ),
  );

  static ThemeData dark() => _build(
    const _Palette(
      brightness: Brightness.dark,
      paper: Color(0xFF14171C),
      card: Color(0xFF1F232A),
      ink: Color(0xFFE8EAED),
      graphite: Color(0xFFAAB1BC),
      rule: Color(0xFF353B45),
      accent: Color(0xFF8AB4F8),
      onAccent: Color(0xFF0F1722),
      bar: Color(0xFF1E3557),
      onBar: Color(0xFFFFFFFF),
      highlight: Color(0xFF283A55),
      error: Color(0xFFF28B82),
    ),
  );

  static ThemeData _build(_Palette p) {
    final scheme = ColorScheme.fromSeed(seedColor: _blue, brightness: p.brightness).copyWith(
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
    final base = ThemeData(colorScheme: scheme, brightness: p.brightness);
    final text = base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink);
    TextStyle? heading(TextStyle? style, double size) =>
        style?.copyWith(fontSize: size, fontWeight: FontWeight.w700, letterSpacing: 0, height: 1.2);
    OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: color, width: width),
    );
    const rounded = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8)));

    return base.copyWith(
      scaffoldBackgroundColor: p.paper,
      textTheme: text.copyWith(
        displaySmall: heading(text.displaySmall, 28),
        headlineMedium: heading(text.headlineMedium, 26),
        titleLarge: heading(text.titleLarge, 22),
        titleMedium: text.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        titleSmall: text.titleSmall?.copyWith(fontSize: 15, letterSpacing: 0),
        bodyLarge: text.bodyLarge?.copyWith(fontSize: 17, height: 1.45, letterSpacing: 0),
        bodyMedium: text.bodyMedium?.copyWith(fontSize: 16, height: 1.4, letterSpacing: 0),
        bodySmall: text.bodySmall?.copyWith(fontSize: 14, letterSpacing: 0, color: p.graphite),
        labelSmall: text.labelSmall?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          color: p.graphite,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bar,
        foregroundColor: p.onBar,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleMedium?.copyWith(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: p.onBar,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: p.rule),
        ),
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
        focusedBorder: field(p.accent, 2),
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
          minimumSize: const Size.fromHeight(50),
          shape: rounded,
          textStyle: text.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
          elevation: 0,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          textStyle: text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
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
        backgroundColor: p.card,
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
                  color: p.accent,
                  fontWeight: FontWeight.w700,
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
        elevation: 2,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
        extendedTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.card,
        selectedColor: p.accent,
        disabledColor: p.paper,
        labelStyle: text.bodyMedium?.copyWith(color: p.ink),
        secondaryLabelStyle: text.bodyMedium?.copyWith(color: p.onAccent),
        side: BorderSide(color: p.rule),
        shape: rounded,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: p.card,
          foregroundColor: p.ink,
          selectedBackgroundColor: p.accent,
          selectedForegroundColor: p.onAccent,
          side: BorderSide(color: p.rule),
          textStyle: text.bodyMedium,
        ),
        selectedIcon: const SizedBox.shrink(),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.accent,
          side: BorderSide(color: p.accent),
          minimumSize: const Size.fromHeight(48),
          shape: rounded,
          textStyle: text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: p.rule,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.card,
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
    required this.bar,
    required this.onBar,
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

  /// The top bar (app bars, tab headers) and what's drawn on it.
  final Color bar;
  final Color onBar;

  /// Behind the current tab.
  final Color highlight;
  final Color error;
}
