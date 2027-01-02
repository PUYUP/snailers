import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart' show Routes;
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/in_parts.dart';
import '../../../ui/washi.dart';
import 'collection_widgets.dart';
import '../../stats/stats_words.dart' show spentTime;
import 'labels.dart';
import '../../../ui/packs/pack.dart';
import '../../../i18n/tr.dart';

/// What a moment in an item's history is about.
enum HistoryKind {
  bought('Bought', Icons.receipt_long_outlined, AppTheme.butter),
  uses('Used', Icons.brush_outlined, AppTheme.sage),
  photos('Photos', Icons.photo_camera_outlined, AppTheme.lilac),
  edits('Edits', Icons.edit_outlined, AppTheme.rose);

  const HistoryKind(this._label, this.icon, this.color);

  final String _label;
  String get label => tr(_label);
  final IconData icon;
  final Color color;

  /// Null for the first entry, where it all began.
  static HistoryKind? of(ItemEvent event) => switch (event.type) {
    TypeEnumKnown(value: TypeEnumValue.created) => null,
    TypeEnumKnown(value: TypeEnumValue.acquired || TypeEnumValue.lotUpdated) => bought,
    TypeEnumKnown(
      value: TypeEnumValue.used || TypeEnumValue.materialAdded || TypeEnumValue.usageReversed,
    ) =>
      uses,
    TypeEnumKnown(
      value: TypeEnumValue.photoAdded || TypeEnumValue.photoUpdated || TypeEnumValue.photoRemoved,
    ) =>
      photos,
    _ => edits,
  };
}

/// One stop on the trail: an event, or several of the same on one day (newest first).
class Moment {
  Moment(ItemEvent first) : events = [first];

  final List<ItemEvent> events;

  ItemEvent get event => events.first;
  HistoryKind? get kind => HistoryKind.of(event);
  DateTime get at => event.occurredAt.toLocal();

  static Map<String, Object?> payloadOf(ItemEvent event) => switch (event.payload) {
    final Map<String, Object?> map => map,
    _ => const {},
  };

  /// A live session's photos come as one event.
  static List<Object?> photosOf(ItemEvent event) {
    final payload = payloadOf(event);
    return switch (payload['photos']) {
      final List<Object?> several => several,
      _ => [payload['photo']],
    };
  }

  static int sizeOf(ItemEvent event) =>
      event.type == TypeEnum.photoAdded ? math.max(1, photosOf(event).length) : 1;

  static List<Moment> group(List<ItemEvent> events) {
    final moments = <Moment>[];
    for (final event in events) {
      final at = event.occurredAt.toLocal();
      final last = moments.lastOrNull;
      final together =
          last != null &&
          event.type == last.event.type &&
          (event.type == TypeEnum.used ||
              event.type == TypeEnum.materialAdded ||
              event.type == TypeEnum.photoAdded) &&
          DateUtils.isSameDay(at, last.at);
      together ? last.events.add(event) : moments.add(Moment(event));
    }
    return moments;
  }
}

/// The paper for a moment: a receipt, prints, stickers, or a note of what changed.
class HistoryPiece extends StatelessWidget {
  const HistoryPiece({required this.moment, required this.item, super.key});

  final Moment moment;

  /// Null while it's loading.
  final ItemDetail? item;

  @override
  Widget build(BuildContext context) {
    final event = moment.event;
    final payload = Moment.payloadOf(event);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(moment.at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return switch (event.type) {
      TypeEnumKnown(value: TypeEnumValue.created) => _Beginning(event: event, time: time),
      TypeEnumKnown(value: TypeEnumValue.acquired) => _Till(
        key: PageStorageKey(event.id),
        payload: payload,
        time: time,
        unit: item?.unit ?? '',
        counted: item?.kind.tracksStock ?? true,
      ),
      TypeEnumKnown(
        value: TypeEnumValue.used || TypeEnumValue.materialAdded || TypeEnumValue.usageReversed,
      ) =>
        moment.events.length == 1
            ? _Paper(
                padding: EdgeInsets.zero,
                child: _UseRow(_Use(event), time: time),
              )
            : _Uses(
                key: PageStorageKey(event.id),
                uses: moment.events.map(_Use.new).toList(),
                time: time,
              ),
      TypeEnumKnown(value: TypeEnumValue.photoAdded) => _photos(event, time),
      TypeEnumKnown(value: TypeEnumValue.stockAdjusted) => _Counted(payload: payload, time: time),
      TypeEnumKnown(value: TypeEnumValue.updated) when payload['automatic'] != true => _Changed(
        changes: _changes(payload),
        time: time,
      ),
      TypeEnumKnown(value: TypeEnumValue.lotUpdated || TypeEnumValue.photoUpdated)
          when _changes(payload).keys.any((field) => field != 'position') =>
        _Changed(changes: _changes(payload), time: time),
      _ => _Paper(child: _Line(describeEvent(event), time: time)),
    };
  }

  static Map<String, Object?> _changes(Map<String, Object?> payload) =>
      switch (payload['changes']) {
        final Map<String, Object?> changes => changes,
        _ => const {},
      };

  Widget _photos(ItemEvent event, String time) {
    final ids = {for (final event in moment.events) ...Moment.photosOf(event)};
    final photos = [...?item?.photos.where((photo) => ids.contains(photo.id))];
    if (photos.isEmpty) return _Paper(child: _Line(describeEvent(event), time: time));
    return _Prints(photos: photos, kind: item!.kind, time: time);
  }
}

TextStyle? _quiet(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

TextStyle? _strong(BuildContext context) =>
    Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700);

class _Paper extends StatelessWidget {
  const _Paper({required this.child, this.color, this.onTap, this.padding});

  final Widget child;
  final Color? color;
  final VoidCallback? onTap;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: paperShadow),
      child: Material(
        color: color?.of(context) ?? Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: padding ?? const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// What happened on the left, when on the right.
class _Line extends StatelessWidget {
  const _Line(this.text, {required this.time});

  final String text;
  final String time;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Expanded(child: Text(text, style: _strong(context))),
      const SizedBox(width: 10),
      Text(time, style: _quiet(context)),
    ],
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final Object? text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      '$text',
      style: AppTheme.handwritten(fontSize: 21, color: Theme.of(context).colorScheme.onSurface),
    ),
  );
}

/// Opens and closes what's under it.
class _Unfold extends StatelessWidget {
  const _Unfold({required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final body = open ? child : const SizedBox(width: double.infinity);
    if (MediaQuery.disableAnimationsOf(context)) return body;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: body,
    );
  }
}

/// Opened by a tap, and still open when they come back to it: what's far off the window
/// isn't kept.
mixin _StaysOpen<T extends StatefulWidget> on State<T> {
  late bool _open = PageStorage.maybeOf(context)?.readState(context) as bool? ?? false;

  void _turn() {
    setState(() => _open = !_open);
    PageStorage.maybeOf(context)?.writeState(context, _open);
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? 0.5 : 0,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    child: Icon(Icons.expand_more_rounded, color: Theme.of(context).colorScheme.primary),
  );
}

class _Beginning extends StatelessWidget {
  const _Beginning({required this.event, required this.time});

  final ItemEvent event;
  final String time;

  @override
  Widget build(BuildContext context) => Theme(
    // The paper stays light in the dark theme too.
    data: AppTheme.onPaper(context),
    child: Builder(
      builder: (context) => _Paper(
        color: AppTheme.peach,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Line(describeEvent(event), time: time),
            _Note(tr('where it all began')),
          ],
        ),
      ),
    ),
  );
}

/// A purchase, as the till printed it; a tap unfolds what was in it.
class _Till extends StatefulWidget {
  const _Till({
    required this.payload,
    required this.time,
    required this.unit,
    required this.counted,
    super.key,
  });

  final Map<String, Object?> payload;
  final String time;
  final String unit;
  final bool counted;

  @override
  State<_Till> createState() => _TillState();
}

class _TillState extends State<_Till> with _StaysOpen {
  @override
  Widget build(BuildContext context) {
    final p = widget.payload;
    final units = (p['units'] as num?)?.toInt() ?? 1;
    final price = double.tryParse('${p['unit_price']}');
    String money(double amount) =>
        formatPrice(amount.toStringAsFixed(2), (p['currency'] as String?) ?? '');
    final place = (p['place'] as String?) ?? '';
    final parts = [
      if (p['added'] case final List<Object?> added)
        for (final part in added.whereType<Map<String, Object?>>())
          if ('${part['part'] ?? ''}'.isNotEmpty) part,
    ];
    final words = [
      for (final field in ['reason', 'notes'])
        if (p[field] case final String text when text.isNotEmpty) text,
    ];
    final more = parts.isNotEmpty || words.isNotEmpty;
    final amount = widget.unit.isEmpty ? '×$units' : quantityLabel(units, widget.unit);
    return ReceiptPaper(
      onTap: more ? _turn : null,
      padding: const EdgeInsets.fromLTRB(16, 19, 14, 21),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Line(place.isEmpty ? tr('Bought') : place, time: widget.time),
          const SizedBox(height: 10),
          const DashedRule(),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    if (widget.counted) amount,
                    if (price != null && units > 1) tr('{money} each', {'money': money(price)}),
                  ].join(' · '),
                  style: _quiet(context),
                ),
              ),
              if (price != null)
                Text(
                  money(price * units),
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              if (more) _Chevron(open: _open),
            ],
          ),
          if (more)
            _Unfold(
              open: _open,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InParts(
                    count: parts.length,
                    builder: (_, shown) => Column(
                      children: [
                        for (final part in parts.take(shown))
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              children: [
                                Expanded(child: Text('${part['part']}')),
                                Text('+${part['quantity']}'),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final text in words) _Note(text),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A use of an item in a creation, seen from either side.
class _Use {
  _Use(this.event) : _payload = Moment.payloadOf(event);

  final ItemEvent event;
  final Map<String, Object?> _payload;

  bool get inCreation => _payload['creation'] != null;
  bool get takenBack => event.type == TypeEnum.usageReversed;
  Map<String, Object?> get _ref => switch (_payload['creation'] ?? _payload['material']) {
    final Map<String, Object?> ref => ref,
    _ => const {},
  };
  String? get id => _ref['id'] as String?;

  /// Where to open the creation at.
  String? get usage => inCreation ? _payload['usage'] as String? : null;
  String get name => '${_ref['name'] ?? ''}';
  String get note => (_payload['note'] as String?) ?? '';

  /// Tools are used without a quantity.
  KindEnum get kind => inCreation
      ? KindEnum.creation
      : _payload['quantity'] == null
      ? KindEnum.durable
      : KindEnum.consumable;

  String get what {
    final verb = takenBack
        ? tr('Taken back')
        : inCreation
        ? tr('Used')
        : tr('Added');
    final quantity = _payload['quantity'];
    if (quantity == null) return verb;
    final part = '${_payload['part'] ?? ''}';
    return part.isEmpty ? '$verb $quantity' : '$verb $quantity × $part';
  }
}

class _UseRow extends StatelessWidget {
  const _UseRow(this.use, {this.time});

  final _Use use;
  final String? time;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: use.id == null ? null : () => context.push(Routes.item(use.id!, usage: use.usage)),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: [
          Opacity(
            opacity: use.takenBack ? 0.45 : 1,
            child: SizedBox.square(
              dimension: 54,
              child: ItemThumb(photoUrl: use.event.thumbnail, kind: use.kind, iconSize: 22),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  use.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _strong(context)
                      ?.copyWith(decoration: use.takenBack ? TextDecoration.lineThrough : null),
                ),
                const SizedBox(height: 2),
                Text([use.what, ?time].join(' · '), style: _quiet(context)),
                if (use.note.isNotEmpty) _Note(use.note),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.primary),
        ],
      ),
    ),
  );
}

/// Several on one day: a row of overlapping stickers that unfolds into a list.
class _Uses extends StatefulWidget {
  const _Uses({required this.uses, required this.time, super.key});

  final List<_Use> uses;
  final String time;

  @override
  State<_Uses> createState() => _UsesState();
}

class _UsesState extends State<_Uses> with _StaysOpen {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final uses = widget.uses;
    final things = {for (final use in uses) use.id ?? use.event.id: use}.values.toList();
    final what = uses.first.inCreation
        ? tr('Used in {length} {x}', {
            'length': things.length,
            'x': things.length == 1 ? tr('creation') : tr('creations'),
          })
        : tr('Added {length} {x}', {
            'length': things.length,
            'x': things.length == 1 ? tr('material') : tr('materials'),
          });
    return _Paper(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              onTap: _turn,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Line(what, time: widget.time),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) {
                              const size = 50.0;
                              const step = 38.0;
                              final room = math.max(1, (box.maxWidth - size) ~/ step + 1);
                              final fits = things.length <= room;
                              final shown = fits ? things.length : room - 1;
                              return SizedBox(
                                height: size,
                                child: Stack(
                                  children: [
                                    for (var i = 0; i < shown + (fits ? 0 : 1); i++)
                                      Positioned(
                                        left: step * i,
                                        width: size,
                                        height: size,
                                        child: Transform.rotate(
                                          angle: const [-4, 3, -2, 5][i % 4] * math.pi / 180,
                                          child: Container(
                                            padding: const EdgeInsets.all(2.5),
                                            decoration: BoxDecoration(
                                              color: AppTheme.print,
                                              borderRadius: BorderRadius.circular(14),
                                              boxShadow: paperShadow,
                                            ),
                                            child: i < shown
                                                ? ItemThumb(
                                                    photoUrl: things[i].event.thumbnail,
                                                    kind: things[i].kind,
                                                    iconSize: 20,
                                                    radius: 12,
                                                  )
                                                : Center(
                                                    child: Text(
                                                      '+${things.length - shown}',
                                                      style: theme.textTheme.titleSmall?.copyWith(
                                                        color: AppTheme.ink,
                                                        fontWeight: FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        _Chevron(open: _open),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          _Unfold(
            open: _open,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InParts(
                count: uses.length,
                builder: (_, shown) =>
                    Column(children: [for (final use in uses.take(shown)) _UseRow(use)]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Prints fanned out; a tap lays them on the table, one at a time.
class _Prints extends StatelessWidget {
  const _Prints({required this.photos, required this.kind, required this.time});

  final List<Photo> photos;
  final KindEnum kind;
  final String time;

  static const _max = 4;

  @override
  Widget build(BuildContext context) {
    final shown = photos.take(_max).toList();
    final left = photos.length - shown.length;
    final caption = photos.length == 1 ? photos.first.caption : '';
    return Semantics(
      button: true,
      label: photos.length == 1
          ? tr('Photo added, {time}', {'time': time})
          : tr('{length} photos added, {time}', {'length': photos.length, 'time': time}),
      excludeSemantics: true,
      onTap: () => _look(context),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _look(context),
        child: LayoutBuilder(
          builder: (context, box) {
            final width = math.min(146.0, box.maxWidth * 0.5);
            final step = shown.length < 2
                ? 0.0
                : math.min(width * 0.86, (box.maxWidth - width - 6) / (shown.length - 1));
            return SizedBox(
              height: width * 1.24 + 12,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final (index, photo) in shown.indexed)
                    Positioned(
                      left: 3 + step * index,
                      top: index.isEven ? 0 : 8,
                      width: width,
                      height: width * 1.24,
                      child: Transform.rotate(
                        angle: const [-3.0, 2.5, -1.5, 3.5][index] * math.pi / 180,
                        child: _Print(photo: photo, kind: kind, more: index == _max - 1 ? left : 0),
                      ),
                    ),
                  if (shown.length == 1)
                    Positioned(
                      left: width + 22,
                      right: 0,
                      top: 10,
                      bottom: 10,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(time, style: _quiet(context)),
                          if (caption.isNotEmpty)
                            Flexible(
                              child: Text(
                                caption,
                                overflow: TextOverflow.fade,
                                style: AppTheme.handwritten(
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  void _look(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => _Table(photos: photos, kind: kind),
  );
}

class _Print extends StatelessWidget {
  const _Print({required this.photo, required this.kind, required this.more});

  final Photo photo;
  final KindEnum kind;
  final int more;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(6, 6, 6, 22),
    decoration: const BoxDecoration(color: AppTheme.print, boxShadow: paperShadow),
    child: Stack(
      fit: StackFit.expand,
      children: [
        ItemThumb(photoUrl: photo.thumbnail, kind: kind, radius: 2),
        if (more > 0)
          ColoredBox(
            color: const Color(0x99241D18),
            child: Center(
              child: Text(
                '+$more',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The prints large, one at a time.
class _Table extends StatefulWidget {
  const _Table({required this.photos, required this.kind});

  final List<Photo> photos;
  final KindEnum kind;

  @override
  State<_Table> createState() => _TableState();
}

class _TableState extends State<_Table> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    final caption = photos[_page].caption;
    return Dialog(
      backgroundColor: AppTheme.print,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: AspectRatio(
                  aspectRatio: 4 / 5,
                  child: Stack(
                    children: [
                      ClipRect(
                        child: PhotoPages(
                          count: photos.length,
                          onChanged: (page) => setState(() => _page = page),
                          builder: (_, index) => ColoredBox(
                            color: AppTheme.sand.of(context),
                            child: ItemThumb(
                              photoUrl: photos[index].image,
                              kind: widget.kind,
                              radius: 0,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                      if (photos.length > 1)
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: PhotoCount(page: _page, count: photos.length),
                        ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.handwritten(color: AppTheme.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Close'),
                    color: AppTheme.ink,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stock put right by hand: how much, on a round sticker, and why.
class _Counted extends StatelessWidget {
  const _Counted({required this.payload, required this.time});

  final Map<String, Object?> payload;
  final String time;

  @override
  Widget build(BuildContext context) {
    final delta = (payload['delta'] as num?)?.toInt() ?? 0;
    final part = '${payload['part'] ?? ''}';
    final note = '${payload['note'] ?? ''}';
    return _Paper(
      child: Row(
        children: [
          Transform.rotate(
            angle: -8 * math.pi / 180,
            child: Container(
              width: 54,
              height: 54,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: (delta < 0 ? AppTheme.rose : AppTheme.sage).of(context),
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.print, width: 3),
                boxShadow: paperShadow,
              ),
              child: FittedBox(
                child: Text(
                  '${delta > 0 ? '+' : ''}$delta',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Line(whyCounted(payload), time: time),
                if (payload['automatic'] == true)
                  Text(
                    tr('More was used than there was, on a phone without a connection.'),
                    style: _quiet(context),
                  ),
                if (part.isNotEmpty) Text(part, style: _quiet(context)),
                if (note.isNotEmpty) _Note(note),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What changed, before and after; a tap shows long texts in full.
class _Changed extends StatefulWidget {
  const _Changed({required this.changes, required this.time});

  final Map<String, Object?> changes;
  final String time;

  @override
  State<_Changed> createState() => _ChangedState();
}

class _ChangedState extends State<_Changed> {
  bool _open = false;

  static String _name(String field) => switch (field) {
    'name' => tr('Name'),
    'description' => tr('Notes'),
    'tags' => tr('Hashtags'),
    'unit' => tr('Unit'),
    'status' => tr('Status'),
    'visibility' => tr('Who can see it'),
    'shared_acquisition_fields' => tr('Shared purchase details'),
    'unit_price' => tr('Price each'),
    'minutes_spent' => tr('Time taken'),
    'pack' => tr('Washi'),
    'acquired_on' => tr('Date'),
    'place' => tr('Shop'),
    'place_url' => tr('Shop link'),
    _ => '${field[0].toUpperCase()}${field.substring(1)}'.replaceAll('_', ' '),
  };

  static String _value(String field, Object? value) => switch (value) {
    final String pack when field == 'pack' => WashiPack.of(pack).label,
    null || '' => '',
    final List<Object?> list => [
      for (final each in list)
        field == 'tags'
            ? '#$each'
            : field == 'shared_acquisition_fields'
            ? SharedAcquisitionFieldsEnum.fromJson(each).label
            : '$each',
    ].join(field == 'tags' ? ' ' : ', '),
    _ when field == 'status' => StatusEnum.fromJson(value).label,
    _ when field == 'visibility' => VisibilityEnum.fromJson(value).label,
    final num minutes when field == 'minutes_spent' =>
      minutes == 0 ? '' : spentTime(minutes.toInt()),
    _ when field == 'unit_price' => formatPrice('$value', ''),
    true => tr('Yes'),
    false => tr('No'),
    _ => '$value',
  };

  /// Yes-or-no changes say it all in a stamp.
  static (String, Color)? _stamp(String field, Object? now) => switch ((field, now)) {
    ('published', true) => (tr('Published'), const Color(0xFF2F6B3A)),
    ('visibility', 'public') => (tr('Public'), const Color(0xFF2F6B3A)),
    ('visibility', 'unlisted') => (tr('Link only'), const Color(0xFF5B43A8)),
    ('visibility', 'selected') => (tr('Chosen people'), const Color(0xFF7A4A08)),
    ('visibility', 'followers') => (tr('Followers'), const Color(0xFF1F5F7A)),
    ('visibility', 'private') => (tr('Private'), const Color(0xFFA33A2C)),
    ('archived', true) => (tr('Archived'), const Color(0xFF6A5F56)),
    ('archived', false) => (tr('Out of the archive'), const Color(0xFF6A5F56)),
    ('buy_again', true) => (tr('On the wishlist'), const Color(0xFF7A4A08)),
    ('buy_again', false) => (tr('Off the wishlist'), const Color(0xFF6A5F56)),
    ('sensitive', true) => (tr('Sensitive'), const Color(0xFFA33A2C)),
    ('sensitive', false) => (tr('Not sensitive'), const Color(0xFF6A5F56)),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final stamps = <(String, Color)>[];
    final rows = <(String, String, String)>[];
    for (final MapEntry(key: field, value: change) in widget.changes.entries) {
      final (old, now) = change is Map ? (change['old'], change['new']) : (null, null);
      if (_stamp(field, now) case final stamp?) {
        stamps.add(stamp);
      } else {
        rows.add((_name(field), _value(field, old), _value(field, now)));
      }
    }
    final long = rows.any((row) => row.$2.length > 60 || row.$3.length > 60);
    return _Paper(
      onTap: long ? () => setState(() => _open = !_open) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: stamps.isEmpty
                    ? Text(rows.isEmpty ? tr('Changed') : rows.first.$1, style: _strong(context))
                    : Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          for (final (index, (text, ink)) in stamps.indexed)
                            Transform.rotate(
                              angle: (index.isEven ? -3 : 2) * math.pi / 180,
                              child: InkStamp(text, ink: ink),
                            ),
                        ],
                      ),
              ),
              const SizedBox(width: 10),
              Text(widget.time, style: _quiet(context)),
            ],
          ),
          for (final (index, (name, old, now)) in rows.indexed) ...[
            if (index > 0 || stamps.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(name, style: _strong(context)),
              ),
            if (old.isNotEmpty) _side(context, old, before: true),
            _side(context, now.isEmpty ? tr('Nothing') : now, before: false),
          ],
          if (long)
            Align(
              alignment: Alignment.centerRight,
              child: _Chevron(open: _open),
            ),
        ],
      ),
    );
  }

  Widget _side(BuildContext context, String text, {required bool before}) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            before ? Icons.remove_rounded : Icons.add_rounded,
            size: 18,
            semanticLabel: before ? tr('Before') : tr('After'),
            color: before ? colors.onSurfaceVariant : colors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: _open ? null : 2,
              overflow: _open ? null : TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: before ? colors.onSurfaceVariant : colors.onSurface,
                decoration: before ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
