import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/snail.dart';
import '../../collection/presentation/collection_widgets.dart' show AsyncSection;
import '../application/modules_providers.dart';
import '../hobbies.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationsBell;

/// Home: one tile per hobby, no tab bar. Each hobby's own page has its own tabs.
class HobbyHomePage extends ConsumerWidget {
  const HobbyHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final modules = ref.watch(modulesProvider);
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(modulesProvider.future),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 32),
            children: [
              Row(
                children: [
                  const Snail(width: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'snailog',
                        style: theme.textTheme.displaySmall?.copyWith(fontSize: 44),
                      ),
                    ),
                  ),
                  const NotificationsBell(home: true),
                  IconButton(
                    tooltip: 'Settings',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => context.push(Routes.profile),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 8, 8, 24),
                child: Text(
                  'What are we making today?',
                  style: theme.textTheme.titleLarge?.copyWith(fontFamily: AppTheme.handwriting),
                ),
              ),
              AsyncSection(
                value: modules,
                onRetry: () => ref.invalidate(modulesProvider),
                builder: (all) => _Grid(modules: all),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.modules});

  final List<Module> modules;

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final module in modules)
        if (!module.hidden)
          if (hobbyOf(module.slug) case final hobby?) (module: module, hobby: hobby),
    ];
    if (shown.isEmpty) {
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.only(top: 24, right: 8),
        child: Column(
          children: [
            Text('Every hobby is hidden', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: () => context.push(Routes.hobbies),
              child: const Text('Choose hobbies'),
            ),
          ],
        ),
      );
    }
    // Three a row; each row as tall as its tallest tile (long names, large text).
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth / 3;
          return Wrap(
            runSpacing: 18,
            children: [
              for (final (index, entry) in shown.indexed)
                SizedBox(
                  width: width,
                  child: _HobbyTile(
                    hobby: entry.hobby,
                    open:
                        entry.module.status == ModuleStatusEnum.available &&
                        entry.hobby.home != null,
                    tilt: const [-0.035, 0.026, -0.018, 0.035, -0.026][index % 5],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _HobbyTile extends StatelessWidget {
  const _HobbyTile({required this.hobby, required this.open, required this.tilt});

  final Hobby hobby;
  final bool open;
  final double tilt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: open ? hobby.label : '${hobby.label}, coming soon',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          if (open) {
            context.go(hobby.home!);
          } else {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text('${hobby.label} is coming soon.')));
          }
        },
        child: Column(
          children: [
            const SizedBox(height: 6),
            Transform.rotate(
              angle: tilt,
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: hobby.tile,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(color: theme.colorScheme.outline, offset: const Offset(0, 3)),
                    const BoxShadow(color: Color(0x141F2A44), blurRadius: 14, offset: Offset(0, 8)),
                  ],
                ),
                child: Icon(hobby.icon, size: 44, color: hobby.ink),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              hobby.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (!open)
              Text(
                'soon',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
