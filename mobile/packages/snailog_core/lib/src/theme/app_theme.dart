import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../i18n/tr.dart';
import 'palette.dart';

/// Warm and friendly, with room to breathe: oat pages with white, well-rounded cards,
/// sunny yellow for what to press, brown for links and icons, and dark warm text.
///
/// Yellow is only ever a fill with dark text on it (`tertiary`): as text on a light page
/// it can't be read. Text, links and small icons use brown (`primary`).
///
/// Those are honey's colours. Someone can choose others ([AppPalette]): a colour named here
/// is then dyed where it's shown, with `AppTheme.butter.of(context)`; washi paper and tape
/// do that by themselves. The snail stays orange.
abstract final class AppTheme {
  /// Bright accent for drawings and meters.
  static const orange = Color(0xFFF58A1F);

  /// Ink for icons on the pastel tiles, which stay light in the dark theme too.
  static const ink = Color(0xFF2B211B);

  /// Pastels for tiles: home's boxes and items without a photo.
  static const peach = Color(0xFFF6D6CB);
  static const lilac = Color(0xFFE0D8FF);
  static const sage = Color(0xFFDDE5BF);
  static const butter = Color(0xFFFFE5A6);
  static const rose = Color(0xFFFFD3CF);
  static const sand = Color(0xFFE2D6C6);
  static const sky = Color(0xFFD3E6EC);

  /// The table the pages of a journal or a planner lie on, by day and in the dark.
  static const wood = Color(0xFFFFD88A);
  static const woodInTheDark = Color(0xFF4A3A28);

  /// The card behind an item without a photo.
  static const print = Color(0xFFFFFFFF);

  /// [paper] by lamplight: pastel and white sheets stay light in the dark theme, but not
  /// as bright as by day. Paper that isn't [dyed] keeps its colour whatever the app's are.
  static Color lit(BuildContext context, Color paper, {bool dyed = true}) {
    final color = dyed ? paper.of(context) : paper;
    return Theme.of(context).brightness == Brightness.dark
        ? Color.alphaBlend(const Color(0x243A2410), color)
        : color;
  }

  /// Handwriting, for what's written on a photo. Its font has no letters for Japanese,
  /// Korean, Chinese and Thai: those are written in the plain font, smaller to look the same.
  static TextStyle handwritten({
    double fontSize = 26,
    double height = 1.15,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
  }) {
    final plain = const {
      AppLanguage.japanese,
      AppLanguage.korean,
      AppLanguage.chinese,
      AppLanguage.thai,
    }.contains(appLanguage);
    return TextStyle(
      fontFamily: plain ? 'PlusJakartaSans' : 'Caveat',
      package: 'snailog_core',
      fontSize: plain ? fontSize * 0.74 : fontSize,
      height: plain ? math.max(height, 1.3) : height,
      fontWeight: fontWeight,
      letterSpacing: 0,
      color: color,
    );
  }

  /// A round button with only an icon that's the main thing to do: yellow with dark on it, as those
  /// with words. By itself it would be dark on brown.
  static ButtonStyle mainIcon(BuildContext context, {Size? size}) {
    final colors = Theme.of(context).colorScheme;
    return IconButton.styleFrom(
      backgroundColor: colors.tertiary,
      foregroundColor: colors.onTertiary,
      fixedSize: size,
    );
  }

  /// The light theme in the colours in use, for what's on paper that stays light in the dark.
  static ThemeData onPaper(BuildContext context) => light(AppPalette.on(context));

  static ThemeData light([AppPalette palette = AppPalette.honey]) => _build(
    palette,
    _Palette(
      brightness: Brightness.light,
      paper: palette.page,
      card: const Color(0xFFFFFFFF),
      ink: const Color(0xFF211A16),
      graphite: palette.isHoney ? const Color(0xFF6A5F56) : palette.shade(0.48, 0.03),
      rule: palette.isHoney ? const Color(0xFFE2DACE) : palette.shade(0.89, 0.025),
      accent: palette.accent,
      onAccent: const Color(0xFFFFFFFF),
      highlight: palette.isHoney ? const Color(0xFFFFEBC2) : palette.shade(0.94, 0.05),
      error: const Color(0xFFBF2F24),
    ),
  );

  static ThemeData dark([AppPalette palette = AppPalette.honey]) => _build(
    palette,
    palette.isHoney
        ? const _Palette(
            brightness: Brightness.dark,
            paper: Color(0xFF1B1613),
            card: Color(0xFF2D2620),
            ink: Color(0xFFF4EDE5),
            graphite: Color(0xFFBFB2A6),
            rule: Color(0xFF4A3F35),
            accent: Color(0xFFFFC95C),
            onAccent: Color(0xFF2B1C08),
            highlight: Color(0xFF4A3818),
            error: Color(0xFFF59A8E),
          )
        : _Palette(
            brightness: Brightness.dark,
            paper: palette.shade(0.2, 0.014),
            card: palette.shade(0.275, 0.02),
            ink: palette.shade(0.95, 0.008),
            graphite: palette.shade(0.77, 0.022),
            rule: palette.shade(0.38, 0.028),
            accent: palette.shade(0.86, 0.1),
            onAccent: palette.shade(0.24, 0.04),
            highlight: palette.shade(0.36, 0.055),
            error: const Color(0xFFF59A8E),
          ),
  );

  static ThemeData _build(AppPalette palette, _Palette p) {
    final scheme = ColorScheme.fromSeed(seedColor: palette.button, brightness: p.brightness)
        .copyWith(
          primary: p.accent,
          onPrimary: p.onAccent,
          secondary: p.accent,
          onSecondary: p.onAccent,
          tertiary: palette.button,
          onTertiary: ink,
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
      fontFamily: 'PlusJakartaSans',
      package: 'snailog_core',
      extensions: [palette],
      // The same roomy sizes everywhere; browsers would shrink buttons otherwise.
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
    final text = base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink);
    TextStyle? heading(TextStyle? style, double size) => style?.copyWith(
      fontSize: size,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      height: 1.25,
    );
    OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide(color: color, width: width),
    );
    const pill = StadiumBorder();

    return base.copyWith(
      scaffoldBackgroundColor: p.paper,
      textTheme: text.copyWith(
        displaySmall: heading(text.displaySmall, 32),
        headlineMedium: heading(text.headlineMedium, 28),
        titleLarge: heading(text.titleLarge, 22),
        titleMedium: text.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        titleSmall: text.titleSmall?.copyWith(fontSize: 15, letterSpacing: 0),
        bodyLarge: text.bodyLarge?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w500,
          height: 1.45,
          letterSpacing: 0,
        ),
        bodyMedium: text.bodyMedium?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          height: 1.4,
          letterSpacing: 0,
        ),
        bodySmall: text.bodySmall?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          color: p.graphite,
        ),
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
        titleTextStyle: text.titleMedium?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: p.ink,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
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
          backgroundColor: palette.button,
          foregroundColor: ink,
          disabledBackgroundColor: p.rule,
          disabledForegroundColor: p.graphite,
          minimumSize: const Size.fromHeight(56),
          shape: pill,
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
      progressIndicatorTheme: ProgressIndicatorThemeData(color: palette.dye(orange)),
      dividerTheme: DividerThemeData(color: p.rule, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.ink,
        contentTextStyle: text.bodyMedium?.copyWith(color: p.paper),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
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
        backgroundColor: palette.button,
        foregroundColor: ink,
        elevation: 2,
        shape: pill,
        extendedTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.card,
        selectedColor: palette.button,
        disabledColor: p.paper,
        labelStyle: text.bodyMedium?.copyWith(color: p.ink),
        secondaryLabelStyle: text.bodyMedium?.copyWith(color: ink),
        side: BorderSide(color: p.rule),
        shape: pill,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: p.card,
          foregroundColor: p.ink,
          selectedBackgroundColor: palette.button,
          selectedForegroundColor: ink,
          minimumSize: const Size(0, 48),
          side: BorderSide(color: p.rule),
          textStyle: text.bodyMedium,
        ),
        selectedIcon: const SizedBox.shrink(),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.accent,
          side: BorderSide(color: p.accent, width: 1.5),
          minimumSize: const Size.fromHeight(54),
          shape: pill,
          textStyle: text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: p.rule,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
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
