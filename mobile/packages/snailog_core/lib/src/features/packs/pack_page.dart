import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/packs/moments.dart';
import '../../ui/packs/pack.dart';
import '../../ui/washi.dart' show paperShadow;
import 'pack_choice.dart';
import 'pack_views.dart';
import '../../i18n/tr.dart';

/// All washi packs: tap one to see a page in it, then use it for the app. Or, [picking] one
/// for a creation, that's what it returns.
class PackPage extends ConsumerStatefulWidget {
  const PackPage({this.picking, super.key});

  /// The one the creation wears now.
  final WashiPack? picking;

  @override
  ConsumerState<PackPage> createState() => _PackPageState();
}

class _PackPageState extends ConsumerState<PackPage> {
  /// Null: the one in use.
  late WashiPack? _looking = widget.picking;

  void _look(WashiPack pack) => setState(() => _looking = pack);

  @override
  Widget build(BuildContext context) {
    final inUse = ref.watch(packProvider);
    final looking = _looking ?? inUse;
    final open = ref.watch(packOpenProvider)(looking);
    final picking = widget.picking;
    final now = picking == null && looking == inUse;
    final button = DecoratedBox(
      decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: FilledButton(
                key: const Key('use-pack'),
                onPressed: now
                    ? null
                    : () {
                        if (picking != null && (open || looking == picking)) {
                          Navigator.of(context).pop(looking);
                        } else if (!open) {
                          context.push(Routes.pro);
                        } else {
                          ref.read(packProvider.notifier).choose(looking);
                          setState(() => _looking = null);
                        }
                      },
                child: Text(
                  now
                      ? tr('In use')
                      : tr('Use {label}{x}', {
                          'label': looking.label,
                          'x': open || looking == picking ? '' : tr(' with PRO'),
                        }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Washi'))),
      bottomNavigationBar: button,
      body: LayoutBuilder(
        builder: (context, box) {
          final preview = AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: PackPreview(key: ValueKey(looking.id), pack: looking),
          );
          if (box.maxWidth >= 720) {
            return Row(
              children: [
                Expanded(
                  child: Padding(padding: const EdgeInsets.all(32), child: preview),
                ),
                Expanded(child: _packs(context, looking)),
              ],
            );
          }
          final top = Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 12),
            child: SizedBox(height: 250, child: preview),
          );
          // It stays in sight while looking through them, where there's room for both.
          return box.maxHeight >= 560
              ? Column(
                  children: [
                    top,
                    Expanded(child: _packs(context, looking)),
                  ],
                )
              : _packs(context, looking, top: top);
        },
      ),
    );
  }

  Widget _packs(BuildContext context, WashiPack looking, {Widget? top}) {
    final theme = Theme.of(context);
    Widget heading(String words) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Semantics(
        header: true,
        child: Text(
          words,
          style: AppTheme.handwriting.copyWith(fontSize: 27, color: theme.colorScheme.primary),
        ),
      ),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?top,
          heading(tr('coming up')),
          _ComingUp(looking: looking, onLook: _look),
          for (final group in PackGroup.values) ...[
            heading(group.label),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: LayoutBuilder(
                builder: (context, box) {
                  final across = (box.maxWidth / 130).floor().clamp(3, 5);
                  return Wrap(
                    runSpacing: 12,
                    children: [
                      for (final pack in WashiPack.all.where((pack) => pack.group == group))
                        SizedBox(
                          width: box.maxWidth / across,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: PackTile(
                              pack: pack,
                              chosen: pack == looking,
                              onTap: () => _look(pack),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The packs whose days are on, or near.
class _ComingUp extends ConsumerWidget {
  const _ComingUp({required this.looking, required this.onLook});

  final WashiPack looking;
  final ValueChanged<WashiPack> onLook;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(packClockProvider)();
    final theme = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Row(
        spacing: 12,
        children: [
          for (final (pack, moment) in comingUp(now, count: 4))
            Semantics(
              button: true,
              selected: pack == looking,
              child: Container(
                width: 196,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: paperShadow,
                ),
                foregroundDecoration: pack == looking
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: theme.colorScheme.onSurface, width: 3),
                      )
                    : null,
                child: Material(
                  color: AppTheme.lit(context, pack.paper, dyed: false),
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: Key('soon-${pack.id}'),
                    onTap: () => onLook(pack),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 13, 12, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pack.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: AppTheme.ink,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                spacing: 8,
                                children: [
                                  Flexible(
                                    child: Text(
                                      momentWords(context, moment, now),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: AppTheme.ink,
                                      ),
                                    ),
                                  ),
                                  FreeTag(pack),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Transform.translate(
                          offset: const Offset(-8, 0),
                          child: Transform.rotate(
                            angle: -0.03,
                            child: SizedBox(
                              height: 24,
                              child: OverflowBox(
                                alignment: Alignment.topLeft,
                                maxWidth: 230,
                                child: PackStrip(pack.tapes.first, width: 230, height: 24),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
