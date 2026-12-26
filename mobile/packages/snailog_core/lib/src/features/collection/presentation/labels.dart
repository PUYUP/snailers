import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../stats/stats_words.dart' show spentTime;
import '../../../ui/packs/pack.dart';

/// Words for the API's enums and ledger events. Unknown values (from a newer server)
/// fall back to their raw text instead of crashing.

extension KindLabels on KindEnum {
  String get label => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => 'Material',
    KindEnumKnown(value: KindEnumValue.durable) => 'Tool',
    KindEnumKnown(value: KindEnumValue.creation) => 'Creation',
    KindEnumUnknown(:final rawValue) => rawValue,
  };

  String get plural => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => 'Materials',
    KindEnumKnown(value: KindEnumValue.durable) => 'Tools',
    KindEnumKnown(value: KindEnumValue.creation) => 'Creations',
    KindEnumUnknown(:final rawValue) => rawValue,
  };

  String get explanation => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) =>
      'Used up as you go: stickers, washi tape, paper.',
    KindEnumKnown(value: KindEnumValue.durable) => 'Used again and again: pens, glue, scissors.',
    KindEnumKnown(value: KindEnumValue.creation) =>
      'Made from your materials: a journal page, a card.',
    KindEnumUnknown() => '',
  };

  IconData get icon => switch (this) {
    KindEnumKnown(value: KindEnumValue.consumable) => Icons.style_outlined,
    KindEnumKnown(value: KindEnumValue.durable) => Icons.edit_outlined,
    KindEnumKnown(value: KindEnumValue.creation) => Icons.auto_stories_outlined,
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
    StatusEnumKnown(value: StatusEnumValue.active) => 'In use',
    StatusEnumKnown(value: StatusEnumValue.usedUp) => 'Used up',
    StatusEnumKnown(value: StatusEnumValue.broken) => 'Broken',
    StatusEnumKnown(value: StatusEnumValue.lost) => 'Lost',
    StatusEnumKnown(value: StatusEnumValue.wanted) => 'Wishlist',
    StatusEnumUnknown(:final rawValue) => rawValue,
  };
}

extension VisibilityLabels on VisibilityEnum {
  String get label => switch (this) {
    VisibilityEnumKnown(value: VisibilityEnumValue.private) => 'Private',
    VisibilityEnumKnown(value: VisibilityEnumValue.unlisted) => 'Link only',
    VisibilityEnumKnown(value: VisibilityEnumValue.public) => 'Public',
    VisibilityEnumUnknown(:final rawValue) => rawValue,
  };

  String get explanation => switch (this) {
    VisibilityEnumKnown(value: VisibilityEnumValue.private) => 'Only you can see it.',
    VisibilityEnumKnown(value: VisibilityEnumValue.unlisted) =>
      'Anyone with the link can see it. Private materials stay hidden.',
    VisibilityEnumKnown(value: VisibilityEnumValue.public) =>
      'Anyone can see it. Private materials stay hidden.',
    VisibilityEnumUnknown() => '',
  };
}

extension AcquisitionFieldLabels on SharedAcquisitionFieldsEnum {
  String get label => switch (this) {
    SharedAcquisitionFieldsEnumKnown(value: SharedAcquisitionFieldsEnumValue.price) => 'Price',
    SharedAcquisitionFieldsEnumKnown(value: SharedAcquisitionFieldsEnumValue.place) => 'Where',
    SharedAcquisitionFieldsEnumKnown(value: SharedAcquisitionFieldsEnumValue.date) => 'When',
    SharedAcquisitionFieldsEnumKnown(value: SharedAcquisitionFieldsEnumValue.reason) => 'Why',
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
  return parts.map((p) => '${p.name} ${p.quantity}').join(' · ');
}

/// "about 5 days", "about 3 weeks".
String aboutDays(num days) => switch (days.round()) {
  <= 1 => 'about a day',
  < 14 && final few => 'about $few days',
  final many => 'about ${(many / 7).round()} weeks',
};

/// "1 sheet", "3 sheets", "3 left" (no unit).
String quantityLabel(int quantity, String unit) {
  if (unit.isEmpty) return '$quantity left';
  final plural = quantity == 1 || unit.endsWith('s') ? unit : '${unit}s';
  return '$quantity $plural';
}

/// "IDR 15,000" / "USD 4.50": thousands separated, cents only when there are any.
String formatPrice(String? amount, String currency) {
  if (amount == null) return '';
  final value = double.tryParse(amount);
  if (value == null) return amount;
  final whole = value.truncate();
  final cents = ((value - whole) * 100).round();
  final grouped = whole.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final text = cents == 0 ? grouped : '$grouped.${cents.toString().padLeft(2, '0')}';
  return currency.isEmpty ? text : '$currency $text';
}

/// Currencies without cents: any "." or "," typed is a thousands separator ("15.000").
const _wholeCurrencies = {'IDR', 'JPY', 'KRW', 'VND', 'CLP', 'ISK', 'PYG', 'UGX'};

/// Typed price -> API decimal ("15.000" IDR -> "15000", "4,50" EUR -> "4.50"), or null
/// when there is no number in it. For other currencies a separator followed by one or
/// two digits at the end is the decimal point; any other separator groups thousands.
String? parsePrice(String input, String currency) {
  final text = input.replaceAll(RegExp(r'[^\d.,]'), '');
  if (!text.contains(RegExp(r'\d'))) return null;
  final digitsOnly = text.replaceAll(RegExp('[.,]'), '');
  if (_wholeCurrencies.contains(currency.trim().toUpperCase())) {
    return int.parse(digitsOnly).toString();
  }
  final decimal = RegExp(r'^(.*)[.,](\d{1,2})$').firstMatch(text);
  if (decimal == null) return int.parse(digitsOnly).toString();
  final whole = decimal.group(1)!.replaceAll(RegExp('[.,]'), '');
  return '${whole.isEmpty ? 0 : int.parse(whole)}.${decimal.group(2)!.padRight(2, '0')}';
}

/// One line per purchase: "3 sheets · IDR 15,000 each · Toko A".
String lotSummary(Lot lot, String unit) => [
  quantityLabel(lot.units, unit).replaceAll(' left', ''),
  if (lot.unitPrice != null) '${formatPrice(lot.unitPrice, lot.currency)} each',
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
  String name(Object? ref) => ref is Map ? '“${ref['name']}”' : 'an item';
  String amount() {
    final quantity = p['quantity'];
    final part = p['part'];
    if (quantity == null) return '';
    return (part is String && part.isNotEmpty) ? '$quantity × $part ' : '$quantity ';
  }

  return switch (event.type) {
    TypeEnumKnown(value: TypeEnumValue.created) => 'Added to the collection',
    TypeEnumKnown(value: TypeEnumValue.updated) when p['automatic'] == true =>
      switch (p['changes']) {
        {'status': {'new': 'used_up'}} => 'All used up',
        {'status': {'new': 'active'}} => 'Back in stock',
        final changes => _describeChanges(changes),
      },
    TypeEnumKnown(value: TypeEnumValue.updated) => _describeChanges(p['changes']),
    TypeEnumKnown(value: TypeEnumValue.acquired) => [
      'Bought ${p['units'] ?? ''}',
      if (p['place'] case final String place when place.isNotEmpty) 'at $place',
      if (p['unit_price'] case final price?)
        'for ${formatPrice('$price', (p['currency'] as String?) ?? '')} each',
    ].join(' '),
    TypeEnumKnown(value: TypeEnumValue.lotUpdated) =>
      'Purchase details changed: ${_fieldList(p['changes'])}',
    TypeEnumKnown(value: TypeEnumValue.used) => 'Used ${amount()}in ${name(p['creation'])}',
    TypeEnumKnown(value: TypeEnumValue.materialAdded) => 'Added ${amount()}${name(p['material'])}',
    TypeEnumKnown(value: TypeEnumValue.usageReversed) =>
      p.containsKey('creation')
          ? 'Taken back ${amount()}from ${name(p['creation'])}'
          : 'Removed ${amount()}${name(p['material'])}',
    TypeEnumKnown(value: TypeEnumValue.stockAdjusted) => [
      p['reason'] == 'lost' ? 'Lost' : 'Stock corrected',
      '${(p['delta'] as num? ?? 0) > 0 ? '+' : ''}${p['delta']}',
      if (p['part'] case final String part when part.isNotEmpty) part,
      if (p['note'] case final String note when note.isNotEmpty) '($note)',
    ].join(' '),
    TypeEnumKnown(value: TypeEnumValue.photoAdded) => switch (p['photos']) {
      List(length: > 1 && final count) => '$count photos added',
      _ => 'Photo added',
    },
    TypeEnumKnown(value: TypeEnumValue.photoUpdated) => switch (p['changes']) {
      {'position': {'new': 0}} => 'Photo made the cover',
      {'position': _} => 'Photo moved',
      _ => 'Photo caption changed',
    },
    TypeEnumKnown(value: TypeEnumValue.partAdded) =>
      'Design “${p['part']}” added${(p['quantity'] as num? ?? 0) > 0 ? ' (${p['quantity']} from past purchases)' : ''}',
    TypeEnumKnown(value: TypeEnumValue.takenDown) => 'Removed from public view by a moderator',
    TypeEnumKnown(value: TypeEnumValue.partRenamed) =>
      'Design “${p['old']}” renamed to “${p['new']}”',
    TypeEnumKnown(value: TypeEnumValue.photoRemoved) => 'Photo removed',
    TypeEnumUnknown(:final rawValue) => rawValue.replaceAll('_', ' '),
  };
}

String _describeChanges(Object? changes) {
  if (changes is! Map) return 'Changed';
  final lines = <String>[];
  changes.forEach((field, change) {
    final old = change is Map ? change['old'] : null;
    final value = change is Map ? change['new'] : null;
    lines.add(switch (field) {
      'name' => 'Renamed from “$old” to “$value”',
      'status' => 'Marked as ${StatusEnum.fromJson(value).label.toLowerCase()}',
      'archived' => value == true ? 'Archived' : 'Restored from the archive',
      'published' => 'Published',
      'sensitive' => value == true ? 'Marked as sensitive' : 'No longer marked as sensitive',
      'tags' => 'Tags: ${_tags(value)}',
      'visibility' => 'Now ${VisibilityEnum.fromJson(value).label.toLowerCase()}',
      'shared_acquisition_fields' => 'Shared purchase details: ${_list(value)}',
      'description' => 'Description changed',
      'minutes_spent' =>
        value == 0 ? 'Time taken cleared' : 'Took ${spentTime((value as num).toInt())}',
      'pack' => 'Dressed in ${WashiPack.of('$value').label}',
      'buy_again' => value == true ? 'On the wishlist to buy again' : 'Off the wishlist',
      'unit' => 'Unit changed to “$value”',
      _ => '${'$field'.replaceAll('_', ' ')} changed',
    });
  });
  return lines.join('\n');
}

String _list(Object? values) => values is List && values.isNotEmpty
    ? values.map((v) => SharedAcquisitionFieldsEnum.fromJson(v).label.toLowerCase()).join(', ')
    : 'none';

String _tags(Object? tags) =>
    tags is List && tags.isNotEmpty ? tags.map((t) => '#$t').join(' ') : 'none';

String _fieldList(Object? changes) =>
    changes is Map ? changes.keys.map((k) => '$k'.replaceAll('_', ' ')).join(', ') : '';
