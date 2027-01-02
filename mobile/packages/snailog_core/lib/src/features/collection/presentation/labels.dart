import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../stats/stats_words.dart' show spentTime;
import '../../../ui/packs/pack.dart';
import '../../../i18n/tr.dart';

/// Words for the API's enums and ledger events. Unknown values (from a newer server)
/// fall back to their raw text instead of crashing.

extension KindLabels on KindEnum {
  String get label => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => tr('Material'),
    KindEnumKnown(value: KindEnumValue.durable) => tr('Tool'),
    KindEnumKnown(value: KindEnumValue.creation) => tr('Paper journal'),
    KindEnumKnown(value: KindEnumValue.page) => tr('Digital journal'),
    KindEnumUnknown(:final rawValue) => rawValue,
  };

  String get plural => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => tr('Materials'),
    KindEnumKnown(value: KindEnumValue.durable) => tr('Tools'),
    KindEnumKnown(value: KindEnumValue.creation) => tr('Paper journal'),
    KindEnumKnown(value: KindEnumValue.page) => tr('Digital journal'),
    KindEnumUnknown(:final rawValue) => rawValue,
  };

  String get explanation => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => tr(
      'Used up as you go: stickers, washi tape, paper.',
    ),
    KindEnumKnown(value: KindEnumValue.durable) => tr(
      'Used again and again: pens, glue, scissors.',
    ),
    KindEnumKnown(value: KindEnumValue.creation) => tr(
      'Made from your materials: a journal page, a card.',
    ),
    KindEnumKnown(value: KindEnumValue.page) || KindEnumUnknown() => '',
  };

  IconData get icon => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => Icons.style_outlined,
    KindEnumKnown(value: KindEnumValue.durable) => Icons.edit_outlined,
    KindEnumKnown(value: KindEnumValue.creation) => Icons.auto_stories_outlined,
    KindEnumKnown(value: KindEnumValue.page) => Icons.draw_outlined,
    KindEnumUnknown() => Icons.category_outlined,
  };

  /// Paper colour behind items without a photo.
  Color get tint => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => AppTheme.sage,
    KindEnumKnown(value: KindEnumValue.durable) => AppTheme.lilac,
    _ => AppTheme.peach,
  };

  bool get tracksStock => this != KindEnum.durable;

  /// URL segment of the "new item" page: material, tool, creation.
  String get slug => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => 'material',
    KindEnumKnown(value: KindEnumValue.durable) => 'tool',
    KindEnumKnown(value: KindEnumValue.creation) => 'creation',
    KindEnumKnown(value: KindEnumValue.page) => 'page',
    KindEnumUnknown(:final rawValue) => rawValue,
  };

  static KindEnum? fromSlug(String slug) => switch (slug) {
    'material' => KindEnum.consumable,
    'tool' => KindEnum.durable,
    'creation' => KindEnum.creation,
    _ => null,
  };
}

extension StatusLabels on StatusEnum {
  String get label => switch (this) {
    StatusEnumKnown(value: StatusEnumValue.active) => tr('In use'),
    StatusEnumKnown(value: StatusEnumValue.usedUp) => tr('Used up'),
    StatusEnumKnown(value: StatusEnumValue.broken) => tr('Broken'),
    StatusEnumKnown(value: StatusEnumValue.lost) => tr('Lost'),
    StatusEnumKnown(value: StatusEnumValue.wanted) => tr('Wishlist'),
    StatusEnumUnknown(:final rawValue) => rawValue,
  };
}

extension VisibilityLabels on VisibilityEnum {
  String get label => switch (this) {
    VisibilityEnumKnown(value: VisibilityEnumValue.private) => tr('Private'),
    VisibilityEnumKnown(value: VisibilityEnumValue.selected) => tr('Chosen people'),
    VisibilityEnumKnown(value: VisibilityEnumValue.followers) => tr('Followers'),
    VisibilityEnumKnown(value: VisibilityEnumValue.unlisted) => tr('Link only'),
    VisibilityEnumKnown(value: VisibilityEnumValue.public) => tr('Public'),
    VisibilityEnumUnknown(:final rawValue) => rawValue,
  };

  String get explanation => switch (this) {
    VisibilityEnumKnown(value: VisibilityEnumValue.private) => tr('Only you can see it.'),
    VisibilityEnumKnown(value: VisibilityEnumValue.selected) => tr(
      'Only people you choose. Others with the link can ask to come in.',
    ),
    VisibilityEnumKnown(value: VisibilityEnumValue.followers) => tr(
      'Everyone who follows you. Anyone can follow you without asking.',
    ),
    VisibilityEnumKnown(value: VisibilityEnumValue.unlisted) => tr(
      'Anyone with the link can see it. Private materials stay hidden.',
    ),
    VisibilityEnumKnown(value: VisibilityEnumValue.public) => tr(
      'Anyone can see it. Private materials stay hidden.',
    ),
    VisibilityEnumUnknown() => '',
  };
}

extension AcquisitionFieldLabels on SharedAcquisitionFieldsEnum {
  String get label => switch (this) {
    SharedAcquisitionFieldsEnumKnown(value: SharedAcquisitionFieldsEnumValue.price) => tr('Price'),
    SharedAcquisitionFieldsEnumKnown(value: SharedAcquisitionFieldsEnumValue.place) => tr('Where'),
    SharedAcquisitionFieldsEnumKnown(value: SharedAcquisitionFieldsEnumValue.date) => tr('When'),
    SharedAcquisitionFieldsEnumKnown(value: SharedAcquisitionFieldsEnumValue.reason) => tr('Why'),
    SharedAcquisitionFieldsEnumUnknown(:final rawValue) => rawValue,
  };
}

/// "12 sheets", "Cat 5 · Dog 10", "Used up", or "" for creations.
String stockSummary(Item item) {
  if (item.status != StatusEnum.active) return item.status.label;
  if (!item.kind.tracksStock || item.kind == KindEnum.creation) return item.kind.label;
  final parts = item.parts;
  if (parts.length == 1 && parts.first.isDefault) {
    return quantityLabel(parts.first.quantity, item.unit);
  }
  // A set of a hundred stickers isn't summed up by all their names.
  const few = 3;
  return [
    for (final part in parts.take(few)) '${part.name} ${part.quantity}',
    if (parts.length > few) '+${parts.length - few}',
  ].join(' · ');
}

/// "about 5 days", "about 3 weeks".
String aboutDays(num days) => switch (days.round()) {
  <= 1 => tr('about a day'),
  < 14 && final few => tr('about {few} days', {'few': few}),
  final many => tr('about {round} weeks', {'round': (many / 7).round()}),
};

/// "1 sheet", "3 sheets", "3 left" (no unit).
String quantityLabel(int quantity, String unit) {
  if (unit.isEmpty) return tr('{quantity} left', {'quantity': quantity});
  return unitsLabel(quantity, unit);
}

/// "3 sheets", or "3" (no unit): of what was bought, not what's left.
String unitsLabel(int quantity, String unit) {
  return unit.isEmpty ? '$quantity' : '$quantity ${unitWord(quantity, unit)}';
}

/// "sheets", for more than one.
String unitWord(int quantity, String unit) {
  // Other languages than English don't put an s behind more of them.
  final asIs = quantity == 1 || unit.endsWith('s') || appLanguage != AppLanguage.english;
  return asIs ? tr(unit) : '${unit}s';
}

/// "IDR 15,000" / "USD 4.50" ("Rp15.000" / "USD 4,50" in Indonesian): thousands
/// separated, cents only when there are any.
String formatPrice(String? amount, String currency) {
  if (amount == null) return '';
  final value = double.tryParse(amount);
  if (value == null) return amount;
  final whole = value.truncate();
  final cents = ((value - whole) * 100).round();
  final (thousands, point) = switch (appLanguage) {
    AppLanguage.indonesian ||
    AppLanguage.german ||
    AppLanguage.spanish ||
    AppLanguage.portuguese ||
    AppLanguage.italian => ('.', ','),
    AppLanguage.french || AppLanguage.polish => ('\u00A0', ','),
    _ => (',', '.'),
  };
  final grouped = whole.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => thousands,
  );
  final text = cents == 0 ? grouped : '$grouped$point${cents.toString().padLeft(2, '0')}';
  if (appLanguage == AppLanguage.indonesian && currency == 'IDR') return 'Rp$text';
  return currency.isEmpty ? text : '$currency $text';
}

/// Currencies without cents: any "." or "," typed is a thousands separator ("15.000").
const _wholeCurrencies = {'IDR', 'JPY', 'KRW', 'VND', 'CLP', 'ISK', 'PYG', 'UGX'};

/// How a price is written in it: "15.000", "4.50".
String priceExample(String currency) =>
    formatPrice(_wholeCurrencies.contains(currency.trim().toUpperCase()) ? '15000' : '4.50', '');

/// The server has room for ten digits before the point.
String? _whole(String digits) {
  final number = digits.replaceFirst(RegExp('^0+(?=.)'), '');
  return number.isEmpty
      ? '0'
      : number.length > 10
      ? null
      : number;
}

/// Typed price -> API decimal ("15.000" IDR -> "15000", "4,50" EUR -> "4.50"), or null
/// when there is no number in it, or one that's too big. For other currencies a separator followed by one or
/// two digits at the end is the decimal point; any other separator groups thousands.
String? parsePrice(String input, String currency) {
  final text = input.replaceAll(RegExp(r'[^\d.,]'), '');
  if (!text.contains(RegExp(r'\d'))) return null;
  final digitsOnly = text.replaceAll(RegExp('[.,]'), '');
  if (_wholeCurrencies.contains(currency.trim().toUpperCase())) return _whole(digitsOnly);
  final decimal = RegExp(r'^(.*)[.,](\d{1,2})$').firstMatch(text);
  if (decimal == null) return _whole(digitsOnly);
  final whole = _whole(decimal.group(1)!.replaceAll(RegExp('[.,]'), ''));
  return whole == null ? null : '$whole.${decimal.group(2)!.padRight(2, '0')}';
}

/// One line per purchase: "3 sheets · IDR 15,000 each · Toko A".
String lotSummary(Lot lot, String unit) => [
  unitsLabel(lot.units, unit),
  if (lot.unitPrice != null)
    tr('{formatPrice} each', {'formatPrice': formatPrice(lot.unitPrice, lot.currency)}),
  if (lot.place.isNotEmpty) lot.place,
].join(' · ');

/// What a usage took: "2 × Cat", "1", or "" for tools.
String usageAmount(Usage usage) {
  final quantity = usage.quantity;
  if (quantity == null) return '';
  final part = usage.partName;
  return part == null || part.isEmpty ? '$quantity' : '$quantity × $part';
}

/// A sentence for one entry of an item's history.
String describeEvent(ItemEvent event) {
  final p = switch (event.payload) {
    final Map<String, Object?> map => map,
    _ => const <String, Object?>{},
  };
  String name(Object? ref) => ref is Map ? '“${ref['name']}”' : tr('an item');
  String amount() {
    final quantity = p['quantity'];
    final part = p['part'];
    if (quantity == null) return '';
    return (part is String && part.isNotEmpty) ? '$quantity × $part ' : '$quantity ';
  }

  return switch (event.type) {
    TypeEnumKnown(value: TypeEnumValue.created) => tr('Added to the collection'),
    TypeEnumKnown(value: TypeEnumValue.updated) when p['automatic'] == true =>
      switch (p['changes']) {
        {'status': {'new': 'used_up'}} => tr('All used up'),
        {'status': {'new': 'active'}} => tr('Back in stock'),
        final changes => _describeChanges(changes),
      },
    TypeEnumKnown(value: TypeEnumValue.updated) => _describeChanges(p['changes']),
    TypeEnumKnown(value: TypeEnumValue.acquired) => [
      tr('Bought {x}', {'x': p['units'] ?? ''}),
      if (p['place'] case final String place when place.isNotEmpty)
        tr('at {place}', {'place': place}),
      if (p['unit_price'] case final price?)
        tr('for {formatPrice} each', {
          'formatPrice': formatPrice('$price', (p['currency'] as String?) ?? ''),
        }),
    ].join(' '),
    TypeEnumKnown(value: TypeEnumValue.lotUpdated) => tr('Purchase details changed: {fieldList}', {
      'fieldList': _fieldList(p['changes']),
    }),
    TypeEnumKnown(value: TypeEnumValue.used) => tr('Used {amount}in {name}', {
      'amount': amount(),
      'name': name(p['creation']),
    }),
    TypeEnumKnown(value: TypeEnumValue.materialAdded) => tr('Added {amount}{name}', {
      'amount': amount(),
      'name': name(p['material']),
    }),
    TypeEnumKnown(value: TypeEnumValue.usageReversed) =>
      p.containsKey('creation')
          ? tr('Taken back {amount}from {name}', {'amount': amount(), 'name': name(p['creation'])})
          : tr('Removed {amount}{name}', {'amount': amount(), 'name': name(p['material'])}),
    TypeEnumKnown(value: TypeEnumValue.stockAdjusted) => [
      whyCounted(p),
      '${(p['delta'] as num? ?? 0) > 0 ? '+' : ''}${p['delta']}',
      if (p['part'] case final String part when part.isNotEmpty) part,
      if (p['note'] case final String note when note.isNotEmpty) '($note)',
    ].join(' '),
    TypeEnumKnown(value: TypeEnumValue.photoAdded) => switch (p['photos']) {
      List(length: > 1 && final count) => tr('{count} photos added', {'count': count}),
      _ => tr('Photo added'),
    },
    TypeEnumKnown(value: TypeEnumValue.photoUpdated) => switch (p['changes']) {
      {'position': {'new': 0}} => tr('Photo made the cover'),
      {'position': _} => tr('Photo moved'),
      _ => tr('Photo caption changed'),
    },
    TypeEnumKnown(value: TypeEnumValue.partAdded) => tr('Design “{x}” added{x2}', {
      'x': p['part'],
      'x2': (p['quantity'] as num? ?? 0) > 0
          ? tr(' ({x} from past purchases)', {'x': p['quantity']})
          : '',
    }),
    TypeEnumKnown(value: TypeEnumValue.takenDown) => tr('Removed from public view by a moderator'),
    TypeEnumKnown(value: TypeEnumValue.partRenamed) => tr('Design “{x}” renamed to “{x2}”', {
      'x': p['old'],
      'x2': p['new'],
    }),
    TypeEnumKnown(value: TypeEnumValue.photoRemoved) => tr('Photo removed'),
    TypeEnumUnknown(:final rawValue) => rawValue.replaceAll('_', ' '),
  };
}

/// What a stock correction was for. One of its own accord: something was used on a phone without
/// a connection that was used up elsewhere meanwhile.
String whyCounted(Map<String, Object?> payload) => payload['reason'] == 'lost'
    ? tr('Lost')
    : payload['automatic'] == true
    ? tr('Stock corrected by itself')
    : tr('Stock corrected');

String _describeChanges(Object? changes) {
  if (changes is! Map) return tr('Changed');
  final lines = <String>[];
  changes.forEach((field, change) {
    final old = change is Map ? change['old'] : null;
    final value = change is Map ? change['new'] : null;
    lines.add(switch (field) {
      'name' => tr('Renamed from “{old}” to “{value}”', {'old': old, 'value': value}),
      'status' => tr('Marked as {toLowerCase}', {
        'toLowerCase': small(StatusEnum.fromJson(value).label),
      }),
      'archived' => value == true ? tr('Archived') : tr('Restored from the archive'),
      'published' => tr('Published'),
      'sensitive' =>
        value == true ? tr('Marked as sensitive') : tr('No longer marked as sensitive'),
      'tags' => tr('Tags: {tags}', {'tags': _tags(value)}),
      'visibility' => tr('Now {toLowerCase}', {
        'toLowerCase': small(VisibilityEnum.fromJson(value).label),
      }),
      'shared_acquisition_fields' => tr('Shared purchase details: {list}', {'list': _list(value)}),
      'description' => tr('Description changed'),
      'minutes_spent' =>
        value == 0
            ? tr('Time taken cleared')
            : tr('Took {spentTime}', {'spentTime': spentTime((value as num).toInt())}),
      'pack' => tr('Dressed in {label}', {'label': WashiPack.of('$value').label}),
      'buy_again' => value == true ? tr('On the wishlist to buy again') : tr('Off the wishlist'),
      'unit' => tr('Unit changed to “{value}”', {'value': value}),
      _ => tr('{field} changed', {'field': tr('$field'.replaceAll('_', ' '))}),
    });
  });
  return lines.join('\n');
}

String _list(Object? values) => values is List && values.isNotEmpty
    ? values.map((v) => small(SharedAcquisitionFieldsEnum.fromJson(v).label)).join(', ')
    : tr('none');

String _tags(Object? tags) =>
    tags is List && tags.isNotEmpty ? tags.map((tag) => '#$tag').join(' ') : tr('none');

String _fieldList(Object? changes) =>
    changes is Map ? changes.keys.map((k) => tr('$k'.replaceAll('_', ' '))).join(', ') : '';
