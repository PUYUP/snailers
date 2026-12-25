import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

/// The hobby an app is for. Each hobby ships as its own app (snailog journal, snailog
/// catch, ...) built on this core; the app says which with [hobbyProvider]. The server
/// learns it from the X-Snailog-App header, and every list is narrowed to [module].
@immutable
class Hobby {
  const Hobby({
    required this.module,
    required this.appName,
    required this.label,
    required this.icon,
    required this.tile,
    required this.ink,
    this.materialsLabel = 'Materials',
    this.toolsLabel = 'Tools',
  });

  final ModuleEnum module;

  /// The app's name, as on the store and the home screen: "snailog journal".
  final String appName;

  /// The hobby itself: "Journaling".
  final String label;
  final IconData icon;

  /// The hobby's colours: a light tile and the ink drawn on it (light and dark alike).
  final Color tile;
  final Color ink;

  /// What this hobby calls what it uses up, and what it uses again and again.
  final String materialsLabel;
  final String toolsLabel;
}

/// The hobby of the running app. Each app overrides it in its `main.dart`.
final hobbyProvider = Provider<Hobby>(
  (ref) => throw UnimplementedError('Override hobbyProvider in the app (main.dart).'),
);
