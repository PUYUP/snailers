import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/packs/moments.dart';
import '../../ui/packs/pack.dart';
import 'pack_choice.dart';
import 'pack_page.dart';
import 'pack_views.dart';
import '../../i18n/tr.dart';

/// Whether a creation can wear [pack]: one it [had] already stays, also after PRO ended.
bool canWear(WidgetRef ref, WashiPack pack, {WashiPack? had}) =>
    pack == had || ref.read(packOpenProvider)(pack);

/// The pack of one creation, picked from a row; "See all" has them in their groups.
class PackPicker extends ConsumerStatefulWidget {
  const PackPicker({required this.value, required this.onChanged, this.title, super.key});

  final WashiPack value;
  final ValueChanged<WashiPack> onChanged;

  /// Where the page doesn't say already what this is.
  final String? title;

  @override
  ConsumerState<PackPicker> createState() => _PackPickerState();
}

class _PackPickerState extends ConsumerState<PackPicker> {
  final _scroll = ScrollController();
  late List<WashiPack> _row = _sorted(widget.value);

  /// The one picked, the app's own, those whose days are near, the free ones, the rest.
  List<WashiPack> _sorted(WashiPack first) => {
    first,
    ref.read(packProvider),
    for (final (pack, _) in comingUp(ref.read(packClockProvider)())) pack,
    for (final pack in WashiPack.all)
      if (pack.free) pack,
    ...WashiPack.all,
  }.toList();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _seeAll() async {
    final picked = await Navigator.of(context)
        .push<WashiPack>(MaterialPageRoute(builder: (_) => PackPage(picking: widget.value)));
    if (picked == null || !mounted) return;
    setState(() => _row = _sorted(picked));
    if (_scroll.hasClients) _scroll.jumpTo(0);
    widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title ?? '',
                style: AppTheme.handwriting.copyWith(
                  fontSize: 28,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            TextButton(onPressed: _seeAll, child: Text(tr('See all'))),
          ],
        ),
        // Not a list: as high as its tiles are, at any text size.
        SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              for (final pack in _row)
                SizedBox(
                  width: 92,
                  child: PackTile(
                    pack: pack,
                    strips: 2,
                    chosen: pack == widget.value,
                    onTap: () => widget.onChanged(pack),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shows what PRO is, for a pack that can't be used without it. True if it can now.
Future<bool> offerPack(BuildContext context, WidgetRef ref, WashiPack pack) async {
  await context.push<Object?>(Routes.pro);
  return context.mounted && ref.read(packOpenProvider)(pack);
}
