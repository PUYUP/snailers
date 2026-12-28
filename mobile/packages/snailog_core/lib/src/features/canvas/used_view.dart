import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';
import 'used.dart';

/// One in a list: what it is, and how much of it.
typedef UsedRow = ({UsedKind kind, String id, double? amount, String name});

/// One square out of a picture of [Swatches], on a bit of paper.
class Swatch extends StatelessWidget {
  const Swatch(this.sheet, this.index, {this.side = 64, super.key});

  /// The whole picture; null while it isn't there yet.
  final ImageProvider? sheet;
  final int index;
  final double side;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: side,
    child: DecoratedBox(
      decoration: BoxDecoration(
        // Light in the dark theme too: ink is for paper.
        color: const Color(0xFFF7EFE0),
        borderRadius: BorderRadius.circular(side * 0.2),
      ),
      child: sheet == null
          ? null
          : ClipRRect(
              borderRadius: BorderRadius.circular(side * 0.2),
              child: OverflowBox(
                alignment: Alignment.topLeft,
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: Transform.translate(
                  offset: Offset(
                    -side * (index % Swatches.across),
                    -side * (index ~/ Swatches.across),
                  ),
                  child: Image(
                    image: sheet!,
                    width: side * Swatches.across,
                    fit: BoxFit.fitWidth,
                    alignment: Alignment.topLeft,
                    filterQuality: FilterQuality.medium,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => const SizedBox(),
                  ),
                ),
              ),
            ),
    ),
  );
}

/// A picture that was drawn here, for a [Swatch].
class DrawnImage extends ImageProvider<DrawnImage> {
  DrawnImage(this._image);

  final ui.Image _image;

  @override
  Future<DrawnImage> obtainKey(ImageConfiguration configuration) => Future.value(this);

  @override
  ImageStreamCompleter loadImage(DrawnImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Future.value(ImageInfo(image: _image.clone())));

  void dispose() {
    unawaited(evict());
    _image.dispose();
  }
}

/// All that a page or a book was made with: kind by kind, each with how it looks.
class UsedSheet extends StatefulWidget {
  const UsedSheet({
    required this.title,
    required this.rows,
    this.draw,
    this.picture,
    this.onFind,
    super.key,
  });

  final String title;

  /// In the order of the picture.
  final List<UsedRow?> rows;

  /// Draws how they look; or else there's a [picture] of that already.
  final Future<ui.Image> Function()? draw;
  final ImageProvider? picture;

  /// To where one is on the page.
  final ValueChanged<UsedRow>? onFind;

  static Future<void> open(BuildContext context, UsedSheet sheet) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
      child: sheet,
    ),
  );

  @override
  State<UsedSheet> createState() => _UsedSheetState();
}

class _UsedSheetState extends State<UsedSheet> {
  DrawnImage? _drawn;

  @override
  void initState() {
    super.initState();
    if (widget.draw case final draw?) unawaited(_draw(draw));
  }

  Future<void> _draw(Future<ui.Image> Function() draw) async {
    final image = await draw();
    if (!mounted) return image.dispose();
    setState(() => _drawn = DrawnImage(image));
  }

  @override
  void dispose() {
    _drawn?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sheet = _drawn ?? widget.picture;
    final kinds = <UsedKind, List<(int, UsedRow)>>{};
    for (final (index, row) in widget.rows.indexed) {
      if (row != null) (kinds[row.kind] ??= []).add((index, row));
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Text(
          tr('What was used'),
          style: AppTheme.handwritten(fontSize: 32, color: theme.colorScheme.onSurface),
        ),
        Text(
          widget.onFind == null
              ? widget.title
              : '${widget.title}  ·  ${tr('Tap one to find it on the page.')}',
          style: theme.textTheme.bodyLarge,
        ),
        for (final MapEntry(key: kind, value: rows) in kinds.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 20, bottom: 10),
            child: Row(
              children: [
                Expanded(child: Text(kind.label, style: theme.textTheme.titleMedium)),
                if (rows.length > 1 && rows.first.$2.amount != null)
                  Text(
                    amountText(kind, rows.fold(0, (sum, one) => sum! + (one.$2.amount ?? 0))),
                    style: theme.textTheme.titleMedium,
                  ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, box) {
              const between = 12.0;
              final across = math.max(4, (box.maxWidth / 96).floor());
              final wide = (box.maxWidth - between * (across - 1)) / across;
              return Wrap(
                spacing: between,
                runSpacing: 14,
                children: [
                  for (final (index, row) in rows)
                    SizedBox(
                      width: wide,
                      child: _Tile(
                        row,
                        Swatch(sheet, index, side: wide),
                        onTap: widget.onFind == null || row.kind == UsedKind.paper
                            ? null
                            : () => widget.onFind!(row),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.row, this.swatch, {this.onTap});

  final UsedRow row;
  final Widget swatch;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = amountText(row.kind, row.amount);
    return Semantics(
      button: onTap != null,
      label: [row.name, if (amount.isNotEmpty) amount].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            swatch,
            const SizedBox(height: 5),
            if (amount.isNotEmpty)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  amount,
                  maxLines: 1,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
