import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/preferences.dart';
import '../../theme/app_theme.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import 'app_store.dart';
import '../../i18n/tr.dart';

/// A newer version to tell about, by its number; null when there's none, or they said
/// "Later" to it less than a week ago. Looked up when the app starts, and again when it
/// comes back to the front after a while.
class NewVersionController extends AsyncNotifier<int?> {
  static const _versionKey = 'update_later_version';
  static const _untilKey = 'update_later_until';
  static const _lookAgain = Duration(hours: 6);
  static const _later = Duration(days: 7);

  @override
  Future<int?> build() async {
    final store = ref.watch(appStoreProvider);
    if (store == null) return null;
    final looked = DateTime.now();
    final lifecycle = AppLifecycleListener(
      onResume: () {
        if (DateTime.now().difference(looked) >= _lookAgain) ref.invalidateSelf();
      },
    );
    ref.onDispose(lifecycle.dispose);
    final int? version;
    try {
      version = await store.newVersion();
    } on Object {
      return null; // not installed from the shop, or it can't be reached: nothing to tell
    }
    final preferences = ref.read(preferencesProvider);
    final until = preferences?.getInt(_untilKey) ?? 0;
    final putOff =
        preferences?.getInt(_versionKey) == version &&
        DateTime.now().millisecondsSinceEpoch < until;
    return putOff ? null : version;
  }

  void later() {
    final version = state.value;
    if (version == null) return;
    ref.read(preferencesProvider)
      ?..setInt(_versionKey, version)
      ..setInt(_untilKey, DateTime.now().add(_later).millisecondsSinceEpoch);
    state = const AsyncData(null);
  }
}

final newVersionProvider = AsyncNotifierProvider<NewVersionController, int?>(
  NewVersionController.new,
);

/// On Home while a newer version waits in the shop.
class NewVersionPaper extends ConsumerStatefulWidget {
  const NewVersionPaper({super.key});

  @override
  ConsumerState<NewVersionPaper> createState() => _NewVersionPaperState();
}

class _NewVersionPaperState extends ConsumerState<NewVersionPaper> {
  bool _busy = false;

  Future<void> _update() async {
    setState(() => _busy = true);
    try {
      await ref.read(appStoreProvider)?.update();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Google Play didn’t answer. Try again in a moment.'))),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => TapedSheet(
    color: AppTheme.sage,
    tape: const Color(0xFFF5B63F),
    pattern: WashiPattern.dots,
    padding: const EdgeInsets.fromLTRB(18, 22, 18, 10),
    child: Theme(
      data: AppTheme.onPaper(context),
      child: Builder(
        builder: (context) {
          final theme = Theme.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('A new version is here'),
                          style: AppTheme.handwriting.copyWith(
                            fontSize: 27,
                            height: 1.1,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr('It came slowly, but it came. Updating is quicker.'),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  const ExcludeSemantics(child: Snail(width: 54)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _busy ? null : ref.read(newVersionProvider.notifier).later,
                    child: Text(tr('Later')),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _update,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                    child: Text(tr('Update')),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
}
