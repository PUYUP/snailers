import 'package:material_ui/material_ui.dart';

/// "Paper and ink": warm off-white paper, near-black ink, hairline rules and one
/// muted accent (the brand green, like a rubber-stamp impression). Quiet type,
/// lots of air, nothing that competes with the collection itself.
abstract final class AppTheme {
  static const _accent = Color(0xFF3B7A57);

  static ThemeData light() => _build(
    const _Palette(
      brightness: Brightness.light,
      paper: Color(0xFFFAF8F4),
      ink: Color(0xFF1F1E1C),
      graphite: Color(0xFF75716A),
      rule: Color(0xFFDCD7CD),
      accent: _accent,
      error: Color(0xFFB0413E),
    ),
  );

  static ThemeData dark() => _build(
    const _Palette(
      brightness: Brightness.dark,
      paper: Color(0xFF161514),
      ink: Color(0xFFEDE9E1),
      graphite: Color(0xFF9D988F),
      rule: Color(0xFF3A3835),
      accent: Color(0xFF7FB898),
      error: Color(0xFFE08A84),
    ),
  );

  static ThemeData _build(_Palette p) {
    final scheme = ColorScheme.fromSeed(seedColor: _accent, brightness: p.brightness).copyWith(
      primary: p.ink,
      onPrimary: p.paper,
      secondary: p.accent,
      onSecondary: p.paper,
      surface: p.paper,
      onSurface: p.ink,
      onSurfaceVariant: p.graphite,
      outline: p.rule,
      outlineVariant: p.rule,
      error: p.error,
    );
    final base = ThemeData(colorScheme: scheme, brightness: p.brightness);
    final text = base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink);

    return base.copyWith(
      scaffoldBackgroundColor: p.paper,
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(
          fontWeight: FontWeight.w300,
          letterSpacing: -0.6,
          height: 1.15,
        ),
        bodyLarge: text.bodyLarge?.copyWith(height: 1.5),
        bodyMedium: text.bodyMedium?.copyWith(height: 1.5),
        labelSmall: text.labelSmall?.copyWith(
          fontWeight: FontWeight.w500,
          letterSpacing: 2.4,
          color: p.graphite,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.paper,
        foregroundColor: p.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0.2),
      ),
      inputDecorationTheme: InputDecorationTheme(
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        labelStyle: TextStyle(color: p.graphite),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.error) ? p.error : p.graphite,
            letterSpacing: 0.4,
          ),
        ),
        hintStyle: TextStyle(color: p.graphite),
        suffixIconColor: p.graphite,
        border: UnderlineInputBorder(borderSide: BorderSide(color: p.rule)),
        enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: p.rule)),
        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: p.ink, width: 1.2)),
        errorBorder: UnderlineInputBorder(borderSide: BorderSide(color: p.error)),
        focusedErrorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: p.error, width: 1.2),
        ),
        errorStyle: TextStyle(color: p.error),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.ink,
          foregroundColor: p.paper,
          disabledBackgroundColor: p.rule,
          disabledForegroundColor: p.graphite,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, letterSpacing: 0.4),
          elevation: 0,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.ink,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: p.graphite),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.ink),
      dividerTheme: DividerThemeData(color: p.rule, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.ink,
        contentTextStyle: TextStyle(color: p.paper),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        elevation: 0,
      ),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.zero),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.paper,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        elevation: 0,
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected) ? p.ink : p.graphite,
          ),
        ),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 11, letterSpacing: 0.6, color: p.ink, fontWeight: FontWeight.w500),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.ink,
        foregroundColor: p.paper,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.paper,
        selectedColor: p.ink,
        disabledColor: p.paper,
        labelStyle: TextStyle(color: p.ink, fontSize: 13, letterSpacing: 0.2),
        secondaryLabelStyle: TextStyle(color: p.paper, fontSize: 13, letterSpacing: 0.2),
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
          textStyle: const TextStyle(fontSize: 13, letterSpacing: 0.2),
        ),
        selectedIcon: const SizedBox.shrink(),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          side: BorderSide(color: p.rule),
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0.3),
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
    required this.ink,
    required this.graphite,
    required this.rule,
    required this.accent,
    required this.error,
  });

  final Brightness brightness;
  final Color paper;
  final Color ink;
  final Color graphite;
  final Color rule;
  final Color accent;
  final Color error;
}
