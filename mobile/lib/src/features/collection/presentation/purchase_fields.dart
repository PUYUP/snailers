import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import 'labels.dart';

/// Form state for one purchase (a lot): how many, price, place, date, why.
class PurchaseDraft {
  PurchaseDraft() : editing = false;

  /// Editing a recorded purchase: its units are fixed (stock corrections handle those).
  PurchaseDraft.of(Lot lot) : editing = true {
    units.text = '${lot.units}';
    price.text = lot.unitPrice == null ? '' : formatPrice(lot.unitPrice, '').trim();
    currency.text = lot.currency.isEmpty ? 'IDR' : lot.currency;
    place.text = lot.place;
    placeUrl.text = lot.placeUrl;
    reason.text = lot.reason;
    date = lot.acquiredOn == null ? null : DateTime.parse(lot.acquiredOn!);
  }

  final bool editing;
  final units = TextEditingController(text: '1');
  final price = TextEditingController();
  final currency = TextEditingController(text: 'IDR');
  final place = TextEditingController();
  final placeUrl = TextEditingController();
  final reason = TextEditingController();
  DateTime? date = DateTime.now();

  /// Nothing worth saving beyond the defaults.
  bool get isEmpty =>
      price.text.trim().isEmpty &&
      place.text.trim().isEmpty &&
      placeUrl.text.trim().isEmpty &&
      reason.text.trim().isEmpty &&
      (int.tryParse(units.text) ?? 1) == 1;

  String? get _currency => currency.text.trim().isEmpty ? null : currency.text.trim().toUpperCase();

  String? get _date {
    final d = date;
    if (d == null) return null;
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  LotCreateRequest toRequest() {
    String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return LotCreateRequest(
      units: int.tryParse(units.text) ?? 1,
      unitPrice: parsePrice(price.text, currency.text),
      currency: _currency,
      place: text(place),
      placeUrl: text(placeUrl),
      reason: text(reason),
      acquiredOn: _date,
    );
  }

  /// Every editable field, so clearing one clears it on the server too.
  PatchedLotUpdateRequest toPatch() => PatchedLotUpdateRequest(
    unitPrice: parsePrice(price.text, currency.text),
    currency: _currency ?? '',
    place: place.text.trim(),
    placeUrl: placeUrl.text.trim(),
    reason: reason.text.trim(),
    acquiredOn: _date,
  );

  void dispose() {
    for (final c in [units, price, currency, place, placeUrl, reason]) {
      c.dispose();
    }
  }
}

class PurchaseFields extends StatefulWidget {
  const PurchaseFields({
    required this.draft,
    required this.kind,
    this.unit = '',
    this.showReason = true,
    super.key,
  });

  final PurchaseDraft draft;
  final KindEnum kind;
  final String unit;

  /// The "Why you bought it" field.
  final bool showReason;

  @override
  State<PurchaseFields> createState() => _PurchaseFieldsState();
}

class _PurchaseFieldsState extends State<PurchaseFields> {
  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: widget.draft.date ?? now,
      firstDate: DateTime(1990),
      lastDate: now,
    );
    if (picked != null) setState(() => widget.draft.date = picked);
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final date = draft.date;
    final unitWord = widget.unit.isEmpty ? 'units' : quantityLabel(2, widget.unit).substring(2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.kind.tracksStock && !draft.editing) ...[
          TextFormField(
            key: const Key('purchase-units'),
            controller: draft.units,
            decoration: InputDecoration(labelText: 'How many $unitWord'),
            keyboardType: TextInputType.number,
            validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? 'Enter at least 1' : null,
          ),
          const SizedBox(height: 20),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                key: const Key('purchase-price'),
                controller: draft.price,
                decoration: const InputDecoration(labelText: 'Price each', hintText: '15.000'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) =>
                    (v ?? '').trim().isEmpty || parsePrice(v!, draft.currency.text) != null
                    ? null
                    : 'Not a price',
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 72,
              child: TextFormField(
                controller: draft.currency,
                decoration: const InputDecoration(labelText: 'Currency'),
                textCapitalization: TextCapitalization.characters,
                maxLength: 3,
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        TextFormField(
          controller: draft.place,
          decoration: const InputDecoration(
            labelText: 'Where',
            hintText: 'Shop, market, a friend…',
          ),
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 20),
        TextFormField(
          controller: draft.placeUrl,
          decoration: const InputDecoration(labelText: 'Shop link (optional)'),
          keyboardType: TextInputType.url,
          autocorrect: false,
          validator: (v) {
            final text = (v ?? '').trim();
            final uri = Uri.tryParse(text);
            return text.isEmpty || (uri != null && uri.hasScheme && uri.host.isNotEmpty)
                ? null
                : 'Use a full link, like https://…';
          },
        ),
        const SizedBox(height: 20),
        InkWell(
          onTap: _pickDate,
          child: InputDecorator(
            decoration: const InputDecoration(labelText: 'When'),
            child: Text(
              date == null ? 'Unknown' : MaterialLocalizations.of(context).formatMediumDate(date),
            ),
          ),
        ),
        if (widget.showReason) ...[
          const SizedBox(height: 20),
          TextFormField(
            controller: draft.reason,
            decoration: const InputDecoration(labelText: 'Why you bought it (optional)'),
            textCapitalization: TextCapitalization.sentences,
            maxLines: null,
          ),
        ],
      ],
    );
  }
}
