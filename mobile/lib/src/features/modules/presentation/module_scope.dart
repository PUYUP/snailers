import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../hobbies.dart';

/// The hobby whose main page this is. Tabs read it to show only that hobby's items,
/// feed and live sessions, and to name things in its words.
class ModuleScope extends InheritedWidget {
  const ModuleScope({required this.hobby, required super.child, super.key});

  final Hobby hobby;

  static Hobby? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ModuleScope>()?.hobby;

  /// The current hobby's module, or null outside one (every hobby).
  static ModuleEnum? moduleOf(BuildContext context) => maybeOf(context)?.module;

  @override
  bool updateShouldNotify(ModuleScope oldWidget) => hobby != oldWidget.hobby;
}

/// Back to the hobby grid, at the start of a hobby's tab headers.
class AllHobbiesButton extends StatelessWidget {
  const AllHobbiesButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (ModuleScope.maybeOf(context) == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'All hobbies',
      icon: const Icon(Icons.apps_rounded),
      onPressed: () => context.go(Routes.home),
    );
  }
}
