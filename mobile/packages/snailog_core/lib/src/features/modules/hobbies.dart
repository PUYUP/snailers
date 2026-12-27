import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../i18n/tr.dart';

/// The hobby an app is for. Each hobby ships as its own app (snailog journal, snailog
/// catch, ...) built on this core; the app says which with [hobbyProvider]. The server
/// learns it from the X-Snailog-App header, and every list is narrowed to [module].
@immutable
class Hobby {
  const Hobby({
    required this.module,
    required this.appName,
    required this._label,
    required this.icon,
    required this.tile,
    required this.ink,
    this.shell = amberShell,
    this._materialsLabel = 'Materials',
    this._toolsLabel = 'Tools',
    this.materialExamples = _journalMaterials,
    this.toolExamples = _journalTools,
  });

  final ModuleEnum module;

  /// The app's name, as on the store and the home screen: "snailog journal".
  final String appName;

  /// The hobby itself: "Journaling".
  final String _label;
  String get label => tr(_label);
  final IconData icon;

  /// The hobby's colours: a light tile and the ink drawn on it (light and dark alike).
  final Color tile;
  final Color ink;

  /// The shell that is the o in "snailog": the hobby's own, like green for bonsai.
  final ShellColors shell;

  /// What this hobby calls what it uses up, and what it uses again and again.
  final String _materialsLabel;
  String get materialsLabel => tr(_materialsLabel);
  final String _toolsLabel;
  String get toolsLabel => tr(_toolsLabel);

  /// Shown while someone has none yet, to say what they are.
  final GearExamples materialExamples;
  final GearExamples toolExamples;
}

/// A snail's shell and the swirl on it.
typedef ShellColors = ({Color shell, Color swirl});

/// snailog journal's.
const ShellColors amberShell = (shell: Color(0xFFF5B63F), swirl: Color(0xFFB4530F));

/// Things of one kind, and what happens to one of them ([example]) from having it to what
/// the app tells about it.
typedef GearExamples = ({List<String> names, String example, List<String> story});

const GearExamples _journalMaterials = (
  names: ['stickers', 'washi tape', 'pretty paper', 'photo film', 'stamps'],
  example: 'a sticker sheet',
  story: [
    'You buy a sheet with 20 stickers, and add it here.',
    'You decorate a page and use 3 of them. Add them to that creation.',
    '17 of 20 left',
  ],
);

const GearExamples _journalTools = (
  names: ['pens', 'scissors', 'a notebook', 'rubber stamps', 'a photo printer'],
  example: 'your favourite pen',
  story: [
    'You add the pen here, once.',
    'Each time it helps you make something, add it to that creation.',
    'Used 12 times, 4 of them this month',
  ],
);

/// The hobby of the running app. Each app overrides it in its `main.dart`.
final hobbyProvider = Provider<Hobby>(
  (ref) => throw UnimplementedError('Override hobbyProvider in the app (main.dart).'),
);
