import 'package:flutter/painting.dart';
import 'package:google_fonts/google_fonts.dart';

import 'canvas_words.dart';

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
  (say('Tulisan tangan', 'Handwritten'), ['Caveat', ..._handwritten.keys]),
  (say('Sambung', 'Flowing'), [..._flowing.keys]),
  (say('Ceria', 'Playful'), [..._playful.keys]),
  (say('Cetak', 'Printed'), ['PlusJakartaSans', ..._printed.keys]),
];

String fontLabel(String font) => switch (font) {
  'PlusJakartaSans' => 'Plus Jakarta',
  _ => font,
};

/// [font] as a style, without a size. One this version doesn't know is written by hand.
TextStyle fontStyle(String font, {bool bold = false}) {
  if (_faces[font] case final face?) {
    return face(fontWeight: bold ? FontWeight.w700 : FontWeight.w400);
  }
  return TextStyle(
    fontFamily: ownFonts.contains(font) ? font : ownFonts.first,
    package: 'snailog_core',
    fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
  );
}

final Set<(String, bool)> _here = {};
bool fontIsHere(String font, {bool bold = false}) =>
    !_faces.containsKey(font) || _here.contains((font, bold));

/// Fetches [font] if need be. False if it couldn't be: there's no internet.
Future<bool> fetchFont(String font, {bool bold = false}) async {
  if (fontIsHere(font, bold: bold)) return true;
  try {
    await GoogleFonts.pendingFonts([fontStyle(font, bold: bold)])
        .timeout(const Duration(seconds: 20));
    _here.add((font, bold));
    return true;
  } on Object {
    return false;
  }
}
