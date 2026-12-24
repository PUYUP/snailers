import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../routing/router.dart';

/// How a hobby looks and where it lives in the app. The server says which hobbies
/// exist, their order and which are open (`GET /modules/`); the app owns the rest.
@immutable
class Hobby {
  const Hobby({
    required this.module,
    required this.label,
    required this.icon,
    required this.tile,
    required this.ink,
    this.home,
    this.inventoryLabel = 'Inventory',
  });

  final ModuleEnum module;
  final String label;
  final IconData icon;

  /// The tile's paper and the icon drawn on it (the same in light and dark).
  final Color tile;
  final Color ink;

  /// The hobby's main page; null while there is nothing in the app for it yet.
  final String? home;

  /// What this hobby calls its supporting gear: one shared inventory underneath.
  final String inventoryLabel;
}

const hobbies = <ModuleEnumValue, Hobby>{
  ModuleEnumValue.journaling: Hobby(
    module: ModuleEnum.journaling,
    label: 'Journaling',
    icon: Icons.menu_book_outlined,
    tile: Color(0xFFF6DDD3),
    ink: Color(0xFF9A3A22),
    home: Routes.feed,
  ),
  ModuleEnumValue.stopMotion: Hobby(
    module: ModuleEnum.stopMotion,
    label: 'Stop motion',
    icon: Icons.movie_creation_outlined,
    tile: Color(0xFFDCE3F2),
    ink: Color(0xFF2E3F73),
  ),
  ModuleEnumValue.spotPost: Hobby(
    module: ModuleEnum.spotPost,
    label: 'Spot post',
    icon: Icons.markunread_mailbox_outlined,
    tile: Color(0xFFF5E6B8),
    ink: Color(0xFF6E5110),
  ),
  ModuleEnumValue.bonsai: Hobby(
    module: ModuleEnum.bonsai,
    label: 'Bonsai',
    icon: Icons.park_outlined,
    tile: Color(0xFFD8E8D2),
    ink: Color(0xFF2F5D3A),
  ),
  ModuleEnumValue.fishing: Hobby(
    module: ModuleEnum.fishing,
    label: 'Fishing',
    icon: Icons.phishing_outlined,
    tile: Color(0xFFD3E7EA),
    ink: Color(0xFF1F5B66),
    inventoryLabel: 'Tackle',
  ),
};

/// The app's look for [module]; null for a hobby this build doesn't know yet.
Hobby? hobbyOf(ModuleEnum module) => switch (module) {
  ModuleEnumKnown(:final value) => hobbies[value],
  ModuleEnumUnknown() => null,
};
