import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/painting.dart';
import 'package:google_fonts/google_fonts.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' show pendingFontFutures;

import '../../i18n/tr.dart';

typedef _Face = TextStyle Function({FontWeight? fontWeight});

/// The two that come with the app; they need no internet.
const ownFonts = ['Caveat', 'PlusJakartaSans'];

/// Fonts from Google Fonts, by the hand they look like. One is fetched when it's first used,
/// and kept on the phone from then on.
final Map<String, _Face> _handwritten = {
  'Patrick Hand': GoogleFonts.patrickHand,
  'Indie Flower': GoogleFonts.indieFlower,
  'Shadows Into Light': GoogleFonts.shadowsIntoLight,
  'Gloria Hallelujah': GoogleFonts.gloriaHallelujah,
  'Kalam': GoogleFonts.kalam,
  'Amatic SC': GoogleFonts.amaticSc,
  'Handlee': GoogleFonts.handlee,
  'Reenie Beanie': GoogleFonts.reenieBeanie,
  'Gaegu': GoogleFonts.gaegu,
  'Homemade Apple': GoogleFonts.homemadeApple,
  'Rock Salt': GoogleFonts.rockSalt,
};

final Map<String, _Face> _flowing = {
  'Pacifico': GoogleFonts.pacifico,
  'Dancing Script': GoogleFonts.dancingScript,
  'Satisfy': GoogleFonts.satisfy,
  'Great Vibes': GoogleFonts.greatVibes,
  'Sacramento': GoogleFonts.sacramento,
  'Lobster': GoogleFonts.lobster,
  'Cookie': GoogleFonts.cookie,
};

final Map<String, _Face> _playful = {
  'Fredoka': GoogleFonts.fredoka,
  'Baloo 2': GoogleFonts.baloo2,
  'Bubblegum Sans': GoogleFonts.bubblegumSans,
  'Chewy': GoogleFonts.chewy,
  'Luckiest Guy': GoogleFonts.luckiestGuy,
  'Press Start 2P': GoogleFonts.pressStart2p,
};

final Map<String, _Face> _printed = {
  'Special Elite': GoogleFonts.specialElite,
  'Courier Prime': GoogleFonts.courierPrime,
  'Playfair Display': GoogleFonts.playfairDisplay,
  'Lora': GoogleFonts.lora,
  'Abril Fatface': GoogleFonts.abrilFatface,
  'Poppins': GoogleFonts.poppins,
  'Oswald': GoogleFonts.oswald,
  'Bebas Neue': GoogleFonts.bebasNeue,
};

final Map<String, _Face> _faces = {..._handwritten, ..._flowing, ..._playful, ..._printed};

List<(String, List<String>)> get fontGroups => [
  (tr('Handwritten'), ['Caveat', ..._handwritten.keys]),
  (tr('Flowing'), [..._flowing.keys]),
  (tr('Playful'), [..._playful.keys]),
  (tr('Printed'), ['PlusJakartaSans', ..._printed.keys]),
];

String fontLabel(String font) => switch (font) {
  'PlusJakartaSans' => 'Plus Jakarta',
  _ => font,
};

/// [font] as a style, without a size or a colour. One this version doesn't know is written by hand.
///
/// It takes nothing over from what's around it: the letters of the app come from a package, and a
/// font that's fetched would be looked for in there, not be found, and look like any other.
TextStyle fontStyle(String font, {bool bold = false}) =>
    _styled(font, bold: bold).copyWith(inherit: false, textBaseline: TextBaseline.alphabetic);

TextStyle _styled(String font, {required bool bold}) {
  if (_faces[font] case final face?) {
    final weight = bold ? FontWeight.w700 : FontWeight.w400;
    final one = (font, bold);
    if (_here.contains(one) || _coming.containsKey(one)) return face(fontWeight: weight);
    // What Google Fonts can be asked to wait for is all there is on its way, so one that's large
    // or doesn't come would hold up the others.
    final others = {...pendingFontFutures};
    final style = face(fontWeight: weight);
    final own = pendingFontFutures.difference(others);
    // Many have one weight, which may be on its way already.
    final sister = _coming[(font, !bold)];
    _coming[one] = () async {
      try {
        await Future.wait(own);
        if (sister != null && !await sister) return false;
        _here.add(one);
        return true;
      } on Object {
        return false;
      } finally {
        _coming.remove(one)?.ignore();
        fontsCome.value++;
      }
    }();
    return style;
  }
  return TextStyle(
    fontFamily: ownFonts.contains(font) ? font : ownFonts.first,
    package: 'snailog_core',
    fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
  );
}

final Set<(String, bool)> _here = {};
final Map<(String, bool), Future<bool>> _coming = {};

/// Tells that one more has come, or won't.
final fontsCome = ValueNotifier(0);

bool fontIsHere(String font, {bool bold = false}) =>
    !_faces.containsKey(font) || _here.contains((font, bold));

/// Fetches [font] if need be. False if it couldn't be: there's no internet.
Future<bool> fetchFont(String font, {bool bold = false}) async {
  if (fontIsHere(font, bold: bold)) return true;
  fontStyle(font, bold: bold);
  final coming = _coming[(font, bold)];
  if (coming == null) return fontIsHere(font, bold: bold);
  return coming.timeout(const Duration(seconds: 20), onTimeout: () => false);
}
