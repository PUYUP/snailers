import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/notifications/application/push_service.dart';
import 'routing/router.dart';
import 'theme/app_theme.dart';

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
    return MaterialApp.router(
      title: 'snailog',
      debugShowCheckedModeBanner: !AppConfig.isProduction,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
