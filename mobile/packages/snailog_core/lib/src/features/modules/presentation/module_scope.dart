import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../hobbies.dart';
import '../../../i18n/tr.dart';

/// The app's hobby, for every page under it: lists show only its items, feed and live
/// sessions, and things are named in its words.
class ModuleScope extends InheritedWidget {
  const ModuleScope({required this.hobby, required super.child, super.key});

  final Hobby hobby;

  static Hobby? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ModuleScope>()?.hobby;

  /// The app's module, or null outside one (every hobby).
  static ModuleEnum? moduleOf(BuildContext context) => maybeOf(context)?.module;

  @override
  bool updateShouldNotify(ModuleScope oldWidget) => hobby != oldWidget.hobby;
}

/// Back to the app's home grid, at the start of a section's header.
class HomeButton extends StatelessWidget {
  const HomeButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr('Home'),
    icon: const Icon(Icons.apps_rounded),
    onPressed: () => context.canPop() ? context.pop() : context.go(Routes.home),
  );
}
