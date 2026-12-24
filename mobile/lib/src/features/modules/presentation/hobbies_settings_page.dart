import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import '../../collection/presentation/collection_widgets.dart' show AsyncSection;
import '../application/modules_providers.dart';
import '../hobbies.dart';

/// Settings › Hobbies on home: every hobby shows unless switched off here.
class HobbiesSettingsPage extends ConsumerWidget {
  const HobbiesSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final modules = ref.watch(modulesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Hobbies on home')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              'Choose what shows on home. Hiding a hobby keeps everything in it: '
              'turn it back on any time.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          AsyncSection(
            value: modules,
            onRetry: () => ref.invalidate(modulesProvider),
            builder: (all) => Column(
              children: [
                for (final module in all)
                  if (hobbyOf(module.slug) case final hobby?)
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 2),
                      secondary: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: hobby.tile,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(hobby.icon, size: 24, color: hobby.ink),
                      ),
                      title: Text(hobby.label),
                      subtitle: Text(
                        module.status == ModuleStatusEnum.available ? 'Open' : 'Coming soon',
                      ),
                      value: !module.hidden,
                      onChanged: (show) => _setShown(context, ref, module.slug, show),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _setShown(BuildContext context, WidgetRef ref, ModuleEnum module, bool show) async {
    try {
      await ref.read(modulesActionsProvider).setHidden(module, hidden: !show);
    } on Exception catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(describeApiError(error))));
    }
  }
}
