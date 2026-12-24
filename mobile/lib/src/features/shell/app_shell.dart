import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../routing/router.dart';
import '../modules/hobbies.dart';
import '../modules/presentation/module_scope.dart';

/// A hobby's main page: its tabs, each keeping its own navigation stack and scroll
/// position. Back from a tab goes to the hobby grid.
class AppShell extends StatelessWidget {
  const AppShell({required this.shell, required this.hobby, super.key});

  final StatefulNavigationShell shell;
  final Hobby hobby;

  List<({String label, IconData icon, IconData selected})> get tabs => [
    (label: 'Feed', icon: Icons.auto_stories_outlined, selected: Icons.auto_stories),
    (label: hobby.inventoryLabel, icon: Icons.inventory_2_outlined, selected: Icons.inventory_2),
    (label: 'Live', icon: Icons.radio_button_unchecked, selected: Icons.radio_button_checked),
    (label: 'Me', icon: Icons.person_outline, selected: Icons.person),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(Routes.home);
      },
      child: ModuleScope(hobby: hobby, child: _scaffold(colors)),
    );
  }

  Widget _scaffold(ColorScheme colors) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: const [
            BoxShadow(color: Color(0x141F2A44), blurRadius: 14, offset: Offset(0, -4)),
          ],
        ),
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          // Tapping the current tab again goes back to its first page.
          onDestinationSelected: (index) =>
              shell.goBranch(index, initialLocation: index == shell.currentIndex),
          destinations: [
            for (final tab in tabs)
              NavigationDestination(
                icon: Icon(tab.icon),
                selectedIcon: Icon(tab.selected),
                label: tab.label,
                tooltip: tab.label,
              ),
          ],
        ),
      ),
    );
  }
}
