import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The five tabs. Each keeps its own navigation stack and scroll position.
class AppShell extends StatelessWidget {
  const AppShell({required this.shell, super.key});

  final StatefulNavigationShell shell;

  static const tabs = [
    (label: 'Feed', icon: Icons.auto_stories_outlined, selected: Icons.auto_stories),
    (label: 'Materials', icon: Icons.style_outlined, selected: Icons.style),
    (label: 'Tools', icon: Icons.edit_outlined, selected: Icons.edit),
    (label: 'Live', icon: Icons.radio_button_unchecked, selected: Icons.radio_button_checked),
    (label: 'Me', icon: Icons.person_outline, selected: Icons.person),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.outlineVariant)),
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
