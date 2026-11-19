import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'routing/router.dart';
import 'theme/app_theme.dart';

class SnailstampApp extends ConsumerWidget {
  const SnailstampApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'snailstamp',
      debugShowCheckedModeBanner: !AppConfig.isProduction,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
