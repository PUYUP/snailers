import 'package:material_ui/material_ui.dart';

import 'oklch.dart';
import '../i18n/tr.dart';

/// Which colours of the wheel go with the one that's picked, by how far round they are.
enum Harmony {
  triangle('Triangle', [120, 240]),
  square('Square', [90, 180, 270]),
  neighbors('Neighbors', [38, -38]),
  opposites('Opposites', [180]);

  const Harmony(this._label, this.turns);

  final String _label;
  String get label => tr(_label);
  final List<double> turns;

  /// The picked one and its company, in the order a line runs through them.
  List<double> get corners => this == neighbors ? const [-38, 0, 38] : [0, ...turns];
}

/// Colours someone mixed: only the hue and how strong are theirs. How light each one is
/// stays ours, so words can be read on any mix, by day and in the dark.
@immutable
class ColorMix {
  const ColorMix({this.hue = 350, this.harmony = Harmony.triangle, this.strength = 0.9});

  /// As it was kept, or null if that makes no sense.
  static ColorMix? parse(String? kept) {
    if (kept?.split(',') case [final hue, final harmony, final strength]) {
      final (h, a, s) = (
        double.tryParse(hue),
        Harmony.values.asNameMap()[harmony],
        double.tryParse(strength),
      );
      if (h != null && h.isFinite && a != null && s != null && s.isFinite) {
        return ColorMix(hue: h % 360, harmony: a, strength: s.clamp(weakest, strongest));
      }
    }
    return null;
  }

  static const weakest = 0.4;
  static const strongest = 1.3;

  /// In degrees around the wheel.
  final double hue;
  final Harmony harmony;
  final double strength;

  ColorMix copyWith({double? hue, Harmony? harmony, double? strength}) => ColorMix(
    hue: hue ?? this.hue,
    harmony: harmony ?? this.harmony,
    strength: strength ?? this.strength,
  );

  @override
  String toString() => '${hue.round()},${harmony.name},${strength.toStringAsFixed(2)}';

  @override
  bool operator ==(Object other) =>
      other is ColorMix &&
      other.hue == hue &&
      other.harmony == harmony &&
      other.strength == strength;

  @override
  int get hashCode => Object.hash(hue, harmony, strength);
}

/// The colours of the whole app. Pages, buttons and text take theirs from the theme;
/// papers and washi tapes name one of honey's colours (`AppTheme.butter`), and
/// [dye] gives what this palette has in its place.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette._({
    required this.id,
    required this._label,
    required this.page,
    required this.button,
    required this.first,
    required this.second,
    required this.third,
    required this.fourth,
    required this.accent,
    this.mix,
  });

  factory AppPalette.mixed(ColorMix mix) {
    final turns = mix.harmony.turns;
    Color of(double lightness, double strength, [double turn = 0]) =>
        oklch(lightness, strength * mix.strength, (mix.hue + turn) % 360);
    return AppPalette._(
      id: 'mix',
      label: tr('my mix'),
      page: of(0.962, 0.014),
      button: of(0.8, 0.14),
      first: of(0.9, 0.075),
      second: of(0.93, 0.06, turns.length > 2 ? turns[2] : turns.first),
      third: of(0.91, 0.07, turns.first),
      fourth: of(0.9, 0.065, turns.length > 1 ? turns[1] : 0),
      accent: of(0.42, 0.12),
      mix: mix,
    );
  }

  /// The app's own.
  static const honey = AppPalette._(
    id: 'honey',
    label: 'Honey',
    page: Color(0xFFF3EFE8),
    button: Color(0xFFFFBB2C),
    first: Color(0xFFFFE5A6),
    second: Color(0xFFFFD3CF),
    third: Color(0xFFDDE5BF),
    fourth: Color(0xFFE0D8FF),
    accent: Color(0xFF84492A),
  );

  static const all = [
    honey,
    AppPalette._(
      id: 'sakura',
      label: 'Sakura',
      page: Color(0xFFFBEFF1),
      button: Color(0xFFF48FA9),
      first: Color(0xFFFFD0DB),
      second: Color(0xFFFFE9C9),
      third: Color(0xFFDCEBD3),
      fourth: Color(0xFFF3D9F2),
      accent: Color(0xFF99304F),
    ),
    AppPalette._(
      id: 'matcha',
      label: 'Matcha',
      page: Color(0xFFF0F3E6),
      button: Color(0xFFA3C45C),
      first: Color(0xFFD3E4A8),
      second: Color(0xFFF6E6BE),
      third: Color(0xFFC4E0CD),
      fourth: Color(0xFFF7D9C4),
      accent: Color(0xFF456318),
    ),
    AppPalette._(
      id: 'ocean',
      label: 'Ocean',
      page: Color(0xFFEAF2F5),
      button: Color(0xFF5CB8D6),
      first: Color(0xFFBCE1EE),
      second: Color(0xFFFFE3B8),
      third: Color(0xFFC7E8DC),
      fourth: Color(0xFFD5DBF8),
      accent: Color(0xFF14607C),
    ),
    AppPalette._(
      id: 'lavender',
      label: 'Lavender',
      page: Color(0xFFF2EFF9),
      button: Color(0xFFAF97EE),
      first: Color(0xFFDCD0FF),
      second: Color(0xFFFFD8E4),
      third: Color(0xFFCFE6E8),
      fourth: Color(0xFFFBE7BE),
      accent: Color(0xFF5A3FA3),
    ),
    AppPalette._(
      id: 'terracotta',
      label: 'Terracotta',
      page: Color(0xFFF7EDE6),
      button: Color(0xFFEE8A5C),
      first: Color(0xFFFAC9AF),
      second: Color(0xFFF8E2B4),
      third: Color(0xFFD5DFC4),
      fourth: Color(0xFFE9D3DD),
      accent: Color(0xFF96401A),
    ),
  ];

  final String id;
  final String _label;
  String get label => tr(_label);

  /// By day. In the dark only its hue counts.
  final Color page;

  /// What to press: always with dark text on it.
  final Color button;

  /// The papers, [first] being the palette's own colour.
  final Color first;
  final Color second;
  final Color third;
  final Color fourth;

  /// Text, links and small icons by day.
  final Color accent;

  /// Null for the ready-made ones.
  final ColorMix? mix;

  /// Those the app has now.
  static AppPalette on(BuildContext context) => Theme.of(context).extension<AppPalette>() ?? honey;

  /// The colour at [hue] on the wheel to mix with.
  static Color wheel(double hue) => oklch(0.8, 0.13, hue % 360);

  bool get isHoney => id == honey.id;

  /// The palette's own hue, at another lightness.
  Color shade(double lightness, double strength) {
    final own = oklchOf(button);
    // As strong as this palette is: a soft mix stays soft everywhere.
    return oklch(lightness, strength * (own.strength / 0.135).clamp(0.3, 1.3), own.hue);
  }

  /// What this palette has in place of one of honey's colours; others stay as they are.
  Color dye(Color color) {
    if (isHoney) return color;
    final dyed = _dyes[color.withValues(alpha: 1).toARGB32()]?.call(this);
    return dyed == null ? color : dyed.withValues(alpha: color.a);
  }

  static Color _deeper(Color paper, double lightness, double strength) {
    final own = oklchOf(paper);
    return oklch(lightness, strength * (own.strength / 0.05).clamp(0.4, 1.2), own.hue);
  }

  static final _dyes = <int, Color Function(AppPalette)>{
    // Papers (AppTheme).
    0xFFFFE5A6: (p) => p.first,
    0xFFFFD3CF: (p) => p.second,
    0xFFDDE5BF: (p) => p.third,
    0xFFE0D8FF: (p) => p.fourth,
    0xFFF6D6CB: (p) => p.shade(0.93, 0.04),
    0xFFE2D6C6: (p) => p.shade(0.88, 0.025),
    0xFFFFF3D6: (p) => p.shade(0.965, 0.02),
    // The line of a planner that's written on.
    0xFFFFE9BD: (p) => p.shade(0.94, 0.05),
    0xFF7A5A33: (p) => p.shade(0.47, 0.06),
    // A star, the wave of a sound that's recorded.
    0xFFE08A00: (p) => p.shade(0.67, 0.15),
    0xFFDD9A23: (p) => p.shade(0.72, 0.13),
    // The table under a journal's page (AppTheme.wood).
    0xFFFFD88A: (p) => p.shade(0.885, 0.07),
    0xFF4A3A28: (p) => p.shade(0.345, 0.04),
    // Tapes.
    0xFFF2937E: (p) => p.shade(0.7, 0.13),
    0xFFF5B63F: (p) => p.button,
    0xFFFFC95C: (p) => p.button,
    0xFFE5766F: (p) => _deeper(p.second, 0.72, 0.13),
    0xFF6FAFB8: (p) => _deeper(p.second, 0.76, 0.1),
    0xFF8DB36B: (p) => _deeper(p.third, 0.73, 0.11),
    0xFF8FAE6B: (p) => _deeper(p.third, 0.73, 0.11),
    0xFFA08BE0: (p) => _deeper(p.fourth, 0.7, 0.12),
    0xFF8E7BD8: (p) => _deeper(p.fourth, 0.67, 0.12),
    0xFFB98A5E: (p) => p.shade(0.65, 0.06),
    0xFFF0E4D6: (p) => p.shade(0.92, 0.02),
    0xFFF6EEE2: (p) => p.page,
    // Meters and charts.
    0xFFF58A1F: (p) => p.shade(0.7, 0.15),
    0xFFD9730D: (p) => p.shade(0.6, 0.14),
    0xFFF5B9A8: (p) => p.shade(0.84, 0.08),
    0xFFFFDF9E: (p) => p.shade(0.9, 0.07),
    0xFFF9B94F: (p) => p.shade(0.8, 0.12),
    0xFFE88A1A: (p) => p.shade(0.67, 0.14),
    0xFFB45F0A: (p) => p.shade(0.52, 0.12),
    0xFF7A4712: (p) => p.shade(0.42, 0.08),
    0xFFB86A17: (p) => p.shade(0.56, 0.11),
    0xFFF09A2B: (p) => p.shade(0.74, 0.13),
    0xFFFFD98C: (p) => p.shade(0.89, 0.08),
  };

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(AppPalette? other, double t) => t < 0.5 ? this : other ?? this;

  @override
  bool operator ==(Object other) => other is AppPalette && other.id == id && other.mix == mix;

  @override
  int get hashCode => Object.hash(id, mix);
}

extension Dyed on Color {
  /// This colour in the palette someone chose for the app.
  Color of(BuildContext context) => AppPalette.on(context).dye(this);
}
