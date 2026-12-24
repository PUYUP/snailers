import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';

/// snailog journal: journal pages, stickers, washi and the pens they're made with.
const journal = Hobby(
  module: ModuleEnum.journaling,
  appName: 'snailog journal',
  label: 'Journaling',
  icon: Icons.menu_book_outlined,
  tile: Color(0xFFF6DDD3),
  ink: Color(0xFF9A3A22),
);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ProviderScope(overrides: [hobbyProvider.overrideWithValue(journal)], child: const SnailogApp()),
  );
}
