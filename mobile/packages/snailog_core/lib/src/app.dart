import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/modules/hobbies.dart';
import 'features/modules/presentation/module_scope.dart';
import 'features/notifications/application/push_service.dart';
import 'routing/router.dart';
import 'theme/app_theme.dart';

/// A snailog app. Its hobby comes from [hobbyProvider], which each app overrides.
class SnailogApp extends ConsumerStatefulWidget {
  const SnailogApp({super.key});

  @override
  ConsumerState<SnailogApp> createState() => _SnailogAppState();
}

class _SnailogAppState extends ConsumerState<SnailogApp> {
  @override
  void initState() {
    super.initState();
    // Push notifications start once someone is signed in (also when the app opens
    // signed in); signing out stops them (AuthController.signOut).
    ref.listenManual(authControllerProvider, (_, next) {
      if (next.value == AuthStatus.signedIn) ref.read(pushServiceProvider).start();
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) {
    final hobby = ref.watch(hobbyProvider);
    return MaterialApp.router(
      title: hobby.appName,
      debugShowCheckedModeBanner: !AppConfig.isProduction,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      routerConfig: ref.watch(routerProvider),
      // Every page knows the app's hobby: lists, names and new items follow it.
      // Pages without a top bar still get status bar icons that show on the page.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: ModuleScope(hobby: hobby, child: child!),
      ),
    );
  }
}
