import 'package:snailog_api/api_v1.dart';

import '../../collection/presentation/labels.dart';

/// One material or tool, however often it was used.
class UsedItem {
  UsedItem(FeedMaterial first)
    : name = first.name,
      kind = first.kind,
      thumbnail = first.thumbnail,
      itemId = first.itemId,
      _uses = [];

  final String name;
  final KindEnum kind;
  final String? thumbnail;

  /// Opens it in the maker's drawer; null when it isn't public.
  final String? itemId;
  final List<FeedMaterial> _uses;

  /// The use with this id is one of it.
  bool has(String usage) => _uses.any((use) => use.usageId == usage);

  int? get count =>
      kind == KindEnum.durable ? null : _uses.fold<int>(0, (sum, use) => sum + (use.quantity ?? 1));

  /// "2 × Cat, 1 × Dog"; its kind when there are no designs to tell apart.
  String get summary {
    final designs = <String, int>{};
    for (final use in _uses) {
      if (use.partName case final part? when part.isNotEmpty) {
        designs[part] = (designs[part] ?? 0) + (use.quantity ?? 1);
      }
    }
    return designs.isEmpty
        ? kind.label
        : designs.entries.map((design) => '${design.value} × ${design.key}').join(', ');
  }

  static List<UsedItem> group(List<FeedMaterial> materials) {
    final used = <Object, UsedItem>{};
    for (final material in materials) {
      used
          .putIfAbsent((material.name, material.kind, material.shareUrl), () => UsedItem(material))
          ._uses
          .add(material);
    }
    return used.values.toList();
  }
}
