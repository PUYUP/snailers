import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';

/// The hobbies of two apps, as their `main.dart` would set them.
const journalApp = Hobby(
  module: ModuleEnum.journaling,
  appName: 'snailog journal',
  label: 'Journaling',
  icon: Icons.menu_book_outlined,
  tile: Color(0xFFF6DDD3),
  ink: Color(0xFF9A3A22),
);

const catchApp = Hobby(
  module: ModuleEnum.fishing,
  appName: 'snailog catch',
  label: 'Fishing',
  icon: Icons.phishing_outlined,
  tile: Color(0xFFD3E7EA),
  ink: Color(0xFF1F5B66),
  materialsLabel: 'Bait',
  toolsLabel: 'Tackle',
);
