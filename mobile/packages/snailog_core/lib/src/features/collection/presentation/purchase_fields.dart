import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/limits.dart';
import '../../../ui/washi.dart';
import 'labels.dart';
import 'paper_fields.dart';
import '../../../i18n/tr.dart';

/// Form state for one purchase (a lot): how many, price, place, date, why.
class PurchaseDraft {
  PurchaseDraft({required String currency}) : editing = false {
    this.currency.text = currency;
  }

  /// Editing a recorded purchase: its units are fixed (stock corrections handle those).
  PurchaseDraft.of(Lot lot) : editing = true {
    units.text = '${lot.units}';
    price.text = lot.unitPrice == null ? '' : formatPrice(lot.unitPrice, '').trim();
    currency.text = lot.currency;
    place.text = lot.place;
    placeUrl.text = lot.placeUrl;
    reason.text = lot.reason;
    date = lot.acquiredOn == null ? null : DateTime.parse(lot.acquiredOn!);
  }

  final bool editing;
  final units = TextEditingController(text: '1');
  final price = TextEditingController();
  final currency = TextEditingController();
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

  Map<String, TextEditingController> get _words => {
    'units': units,
    'price': price,
    'currency': currency,
    'place': place,
    'placeUrl': placeUrl,
    'reason': reason,
  };

  /// As it's filled in now, to [fill] in again later.
  Map<String, Object?> toJson() => {
    for (final MapEntry(:key, :value) in _words.entries) key: value.text,
    'date': date?.toIso8601String(),
  };

  void fill(Map<String, Object?> json) {
    for (final MapEntry(:key, :value) in _words.entries) {
      value.text = json[key]! as String;
    }
    date = switch (json['date']) {
      final String day => DateTime.parse(day),
      _ => null,
    };
  }

  void dispose() {
    for (final c in _words.values) {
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
  PurchaseDraft get draft => widget.draft;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final first = DateTime(1950);
    // Written down elsewhere it can be tomorrow here.
    final date = draft.date ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: date.isAfter(now)
          ? now
          : date.isBefore(first)
          ? first
          : date,
      firstDate: first,
      lastDate: now,
    );
    if (picked != null) setState(() => draft.date = picked);
  }

  /// "IDR 45,000", once there's a price to count with.
  String? get _total {
    final price = double.tryParse(parsePrice(draft.price.text, draft.currency.text) ?? '');
    final units = widget.kind.tracksStock ? int.tryParse(draft.units.text) ?? 0 : 1;
    if (price == null || units < 1) return null;
    return formatPrice(
      (price * units).toStringAsFixed(2),
      draft.currency.text.trim().toUpperCase(),
    ).trim();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counted = widget.kind.tracksStock && !draft.editing;
    final unitWord = widget.unit.isEmpty ? '' : ' ${quantityLabel(2, widget.unit).substring(2)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (counted) ...[
          Center(child: PaperLabel(tr('How many{unitWord}', {'unitWord': unitWord}))),
          const SizedBox(height: 8),
          Center(
            child: CountField(
              fieldKey: const Key('purchase-units'),
              controller: draft.units,
              big: true,
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: 22),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // As wide as its label: that stays on one line in any language, however large.
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 84),
              child: IntrinsicWidth(
                child: PaperField(
                  label: tr('Currency'),
                  controller: draft.currency,
                  capitalization: TextCapitalization.characters,
                  maxLength: 3,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: PaperField(
                fieldKey: const Key('purchase-price'),
                label: widget.kind.tracksStock ? tr('Price each') : tr('Price'),
                hint: priceExample(draft.currency.text),
                controller: draft.price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                validator: (v) =>
                    (v ?? '').trim().isEmpty || parsePrice(v!, draft.currency.text) != null
                    ? null
                    : tr('Not a price'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        PaperField(
          label: tr('Where'),
          hint: tr('Shop, market, a friend…'),
          controller: draft.place,
          maxLength: Limits.place,
          capitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 22),
        PaperField(
          label: tr('Shop link'),
          hint: tr('https://… (optional)'),
          controller: draft.placeUrl,
          maxLength: Limits.web,
          keyboardType: TextInputType.url,
          validator: (v) {
            final text = (v ?? '').trim();
            final uri = Uri.tryParse(text);
            return text.isEmpty || (uri != null && uri.hasScheme && uri.host.isNotEmpty)
                ? null
                : tr('Use a full link, like https://…');
          },
        ),
        const SizedBox(height: 22),
        PaperLabel(tr('When')),
        const SizedBox(height: 8),
        _days(context),
        if (widget.showReason) ...[
          const SizedBox(height: 22),
          PaperField(
            label: tr('Why you bought it'),
            hint: tr('Optional'),
            controller: draft.reason,
            maxLength: Limits.text,
            capitalization: TextCapitalization.sentences,
            maxLines: null,
          ),
        ],
        const SizedBox(height: 22),
        ListenableBuilder(
          listenable: Listenable.merge([draft.price, draft.currency, draft.units]),
          builder: (_, _) => _TotalLine(total: _total),
        ),
      ],
    );
  }

  Widget _days(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = DateUtils.addDaysToDate(today, -1);
    final date = draft.date == null ? null : DateUtils.dateOnly(draft.date!);
    final other = date != today && date != yesterday;
    Widget chip(String label, bool on, VoidCallback onTap, [IconData? icon]) => ChoiceChip(
      avatar: icon == null
          ? null
          : Icon(icon, size: 18, color: on ? AppTheme.ink : Theme.of(context).colorScheme.primary),
      label: Text(label),
      selected: on,
      onSelected: (_) => onTap(),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        chip(tr('Today'), date == today, () => setState(() => draft.date = today)),
        chip(tr('Yesterday'), date == yesterday, () => setState(() => draft.date = yesterday)),
        chip(
          !other
              ? tr('Another day')
              : date == null
              ? tr('Unknown')
              : MaterialLocalizations.of(context).formatMediumDate(date),
          other,
          _pickDate,
          Icons.calendar_today_outlined,
        ),
      ],
    );
  }
}

/// The bottom of a receipt.
class _TotalLine extends StatelessWidget {
  const _TotalLine({required this.total});

  final String? total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const DashedRule(),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(tr('Total'), style: theme.textTheme.titleMedium),
            const SizedBox(width: 12),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.85, end: 1.0).animate(animation),
                    alignment: Alignment.centerRight,
                    child: child,
                  ),
                ),
                child: Align(
                  key: ValueKey(total),
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      total ?? '–',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
