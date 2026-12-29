import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../ui/search_box.dart';

/// One of the designs of a material: all of them in a sheet, with a field to search from the
/// moment there are many. Null when nothing was chosen.
Future<ItemPart?> chooseDesign(
  BuildContext context,
  List<ItemPart> designs, {
  bool anyStock = false,
}) => showModalBottomSheet<ItemPart>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _DesignList(designs: designs, anyStock: anyStock),
);

class _DesignList extends StatefulWidget {
  const _DesignList({required this.designs, required this.anyStock});

  final List<ItemPart> designs;
  final bool anyStock;

  @override
  State<_DesignList> createState() => _DesignListState();
}

class _DesignListState extends State<_DesignList> {
  static const _many = 12;

  String _search = '';

  @override
  Widget build(BuildContext context) {
    final wanted = _search.toLowerCase();
    final found = wanted.isEmpty
        ? widget.designs
        : [
            for (final part in widget.designs)
              if (part.name.toLowerCase().contains(wanted)) part,
          ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(tr('Which design?'), style: Theme.of(context).textTheme.titleMedium),
              ),
              if (widget.designs.length > _many)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: SearchBox(
                    hint: tr('Search'),
                    onChanged: (text) => setState(() => _search = text),
                  ),
                ),
              Flexible(
                child: found.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(tr('Nothing matches'), textAlign: TextAlign.center),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 12),
                        itemCount: found.length,
                        itemBuilder: (context, index) {
                          final part = found[index];
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                            enabled: widget.anyStock || part.quantity > 0,
                            title: Text(part.name.isEmpty ? tr('Design') : part.name),
                            trailing: Text(tr('{quantity} left', {'quantity': part.quantity})),
                            onTap: () => Navigator.pop(context, part),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// To choose a design on the page itself. The first of them, and the chosen one; the others
/// are in a sheet, so a set of a hundred stickers doesn't push the rest off the page.
class DesignChips extends StatelessWidget {
  const DesignChips({
    required this.designs,
    required this.chosen,
    required this.onChosen,
    this.anyStock = false,
    super.key,
  });

  final List<ItemPart> designs;

  /// Its id.
  final String? chosen;
  final ValueChanged<ItemPart> onChosen;

  /// Those that are gone can be chosen as well; without the numbers then.
  final bool anyStock;

  static const _few = 10;

  @override
  Widget build(BuildContext context) {
    final all = designs.length <= _few + 2;
    final shown = all
        ? designs
        : [...designs.take(_few), ...designs.skip(_few).where((part) => part.id == chosen)];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final part in shown)
          ChoiceChip(
            label: Text(anyStock ? part.name : '${part.name} · ${part.quantity}'),
            selected: part.id == chosen,
            onSelected: anyStock || part.quantity > 0 ? (_) => onChosen(part) : null,
          ),
        if (!all)
          ActionChip(
            label: Text('${tr('Show more')} (${designs.length - shown.length})'),
            onPressed: () async {
              final part = await chooseDesign(context, designs, anyStock: anyStock);
              if (part != null) onChosen(part);
            },
          ),
      ],
    );
  }
}
