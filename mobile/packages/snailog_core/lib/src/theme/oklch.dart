import 'dart:math' as math;
import 'dart:ui';

/// A colour the way eyes see it (OKLCH): two with the same [lightness] really look equally
/// light, whatever their [hue], so words on one are as readable as on the other.
typedef Oklch = ({double lightness, double strength, double hue});

/// [strength] is what the screen can show of it: less, if it can't show that much.
Color oklch(double lightness, double strength, double hue) {
  final angle = hue * math.pi / 180;
  var most = strength;
  var rgb = _rgb(lightness, strength, angle);
  if (!_shown(rgb)) {
    var least = 0.0;
    for (var i = 0; i < 14; i++) {
      final middle = (least + most) / 2;
      _shown(_rgb(lightness, middle, angle)) ? least = middle : most = middle;
    }
    rgb = _rgb(lightness, least, angle);
  }
  int byte(double linear) {
    final light = linear.clamp(0.0, 1.0);
    final value = light <= 0.0031308 ? light * 12.92 : 1.055 * math.pow(light, 1 / 2.4) - 0.055;
    return (value * 255).round();
  }

  return Color.fromARGB(255, byte(rgb.$1), byte(rgb.$2), byte(rgb.$3));
}

Oklch oklchOf(Color color) {
  double linear(double value) =>
      value <= 0.04045 ? value / 12.92 : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  final (r, g, b) = (linear(color.r), linear(color.g), linear(color.b));
  double root(double value) => math.pow(value, 1 / 3).toDouble();
  final l = root(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m = root(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = root(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  final x = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
  final y = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
  return (
    lightness: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    strength: math.sqrt(x * x + y * y),
    hue: (math.atan2(y, x) * 180 / math.pi + 360) % 360,
  );
}

(double, double, double) _rgb(double lightness, double strength, double angle) {
  final (a, b) = (strength * math.cos(angle), strength * math.sin(angle));
  double cube(double value) => value * value * value;
  final l = cube(lightness + 0.3963377774 * a + 0.2158037573 * b);
  final m = cube(lightness - 0.1055613458 * a - 0.0638541728 * b);
  final s = cube(lightness - 0.0894841775 * a - 1.2914855480 * b);
  return (
    4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
  );
}

bool _shown((double, double, double) rgb) =>
    [rgb.$1, rgb.$2, rgb.$3].every((channel) => channel > -0.0005 && channel < 1.0005);
