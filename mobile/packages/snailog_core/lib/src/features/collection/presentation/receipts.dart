import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/in_parts.dart';
import '../../../ui/washi.dart';
import 'item_detail_page.dart' show showPurchaseSheet;
import 'labels.dart';
import '../../../i18n/tr.dart';

/// Every purchase of an item as a receipt, newest first: tapped to change it. They're
/// saved as they're added or changed.
class Receipts extends StatelessWidget {
  const Receipts({required this.item, super.key});

  final ItemDetail item;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InParts(
        count: item.lots.length,
        first: 10,
        builder: (context, shown) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final lot in item.lots.reversed.take(shown)) ...[
              _Receipt(lot: lot, item: item, onTap: () => showPurchaseSheet(context, item, lot)),
              const SizedBox(height: 24),
            ],
          ],
        ),
      ),
      DashedButton(
        onTap: () => showPurchaseSheet(context, item),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: item.lots.isEmpty ? 44 : 18),
          child: Column(
            children: [
              Icon(Icons.receipt_long_outlined, size: 28),
              SizedBox(height: 8),
              Text(tr('Add purchase')),
            ],
          ),
        ),
      ),
    ],
  );
}

/// One purchase, as the receipt it came with.
class _Receipt extends StatelessWidget {
  const _Receipt({required this.lot, required this.item, required this.onTap});

  final Lot lot;
  final ItemDetail item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final price = double.tryParse(lot.unitPrice ?? '');
    String money(double amount) => formatPrice(amount.toStringAsFixed(2), lot.currency);
    final units = item.kind.tracksStock
        ? (item.unit.isEmpty ? '×${lot.units}' : quantityLabel(lot.units, item.unit))
        : '';
    Widget row(String left, String right, TextStyle? style) => Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(child: Text(left, style: style)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(right, textAlign: TextAlign.right, style: style),
        ),
      ],
    );
    return ReceiptPaper(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            lot.place.isEmpty ? tr('Purchase') : lot.place,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (lot.acquiredOn case final date?)
            Text(
              MaterialLocalizations.of(context).formatShortDate(DateTime.parse(date)),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          if (lot.reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              lot.reason,
              textAlign: TextAlign.center,
              style: AppTheme.handwritten(fontSize: 22, color: theme.colorScheme.onSurface),
            ),
          ],
          const SizedBox(height: 14),
          const DashedRule(),
          const SizedBox(height: 12),
          if (units.isNotEmpty)
            row(
              units,
              price == null ? '' : tr('{money} each', {'money': money(price)}),
              theme.textTheme.bodyMedium,
            ),
          if (price == null)
            Text(tr('No price written down'), style: theme.textTheme.bodySmall)
          else ...[
            const SizedBox(height: 6),
            row(
              tr('Total'),
              money(price * lot.units),
              theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
          ],
        ],
      ),
    );
  }
}
