part of 'canvas_page.dart';

/// Making washi out of stickers. They lie in a row by themselves; on the strip at the top each
/// can be moved, sized and turned by finger, over the edge of the tape as well.
class _WashiMaker extends StatefulWidget {
  const _WashiMaker(this.editor, {this.old});

  final CanvasEditor editor;
  final OwnWashi? old;

  @override
  State<_WashiMaker> createState() => _WashiMakerState();
}

class _WashiMakerState extends State<_WashiMaker> {
  static const _most = 8;

  /// In one repeat of the pattern.
  static const _mostSpots = 16;

  late final String _id = widget.old?.id ?? 'own_${freshId()}';
  late Color _color = widget.old?.color ?? const Color(0xFFFFE5A6);
  late final List<String> _pictures = [...?widget.old?.pictures];
  late double _size = widget.old?.size ?? 0.8;
  late double _gap = widget.old?.gap ?? 0.15;
  late Lay _lay = widget.old?.lay ?? Lay.straight;
  late List<String> _tags = [...?widget.editor.shelf.tags[_rollTag(_id)]];

  /// Where someone put the stickers, also while a ready arrangement is looked at again.
  late List<WashiSpot> _spots = [...?widget.old?.spots];
  late double _repeat = widget.old?.repeat ?? 1;
  late bool _byHand = widget.old?.byHand ?? false;
  int? _chosen;

  OwnWashi get _made => OwnWashi(
    id: _id,
    color: _color,
    pictures: _pictures,
    size: _size,
    gap: _gap,
    lay: _lay,
    spots: _byHand ? _spots : const [],
    repeat: _byHand ? _repeat : 0,
  );

  WashiSpot? get _one => _byHand && _chosen != null ? _spots.elementAtOrNull(_chosen!) : null;

  /// From here on each sticker lies where a finger puts it, beginning with how they lie now.
  void _takeOver() {
    if (_byHand) return;
    final (:spots, :repeat) = _made.laid;
    _spots = spots;
    _repeat = repeat;
    _byHand = true;
  }

  void _toggle(String id) => setState(() {
    final had = _pictures.remove(id);
    final full = _spots.length >= _mostSpots;
    if (!had && (_pictures.length >= _most || _byHand && full)) return;
    if (!had) _pictures.add(id);
    if (_spots.isEmpty) return;
    _chosen = null;
    if (had) {
      _spots = [..._spots.where((one) => one.picture != id)];
      if (_spots.isEmpty) _byHand = false;
    } else if (full) {
      _spots = [];
    } else {
      // After the others, which stay where they are.
      _spots = [..._spots, WashiSpot(id, Offset(_repeat + (_size + _gap) / 2, 0), size: _size)];
      _repeat += _size + _gap;
      if (_byHand) _chosen = _spots.length - 1;
    }
  });

  void _change(WashiSpot Function(WashiSpot one) to) => setState(() {
    final at = _chosen!;
    _spots = [for (final (index, one) in _spots.indexed) index == at ? to(one).kept : one];
  });

  void _copy() => setState(() {
    final one = _one!;
    _spots = [..._spots, one.but(at: Offset((one.at.dx + one.size * 0.6) % _repeat, one.at.dy))];
    _chosen = _spots.length - 1;
  });

  void _drop() => setState(() {
    final gone = _one!.picture;
    _spots = [..._spots]..removeAt(_chosen!);
    if (!_spots.any((one) => one.picture == gone)) _pictures.remove(gone);
    if (_spots.isEmpty) _byHand = false;
    _chosen = null;
  });

  void _setSize(double value) {
    if (_one != null) return _change((one) => one.but(size: value));
    setState(() {
      if (_byHand) {
        _spots = [for (final one in _spots) one.but(size: one.size * value / _size).kept];
      }
      _size = value;
    });
  }

  /// More or less room between them: the whole pattern gets longer or shorter.
  void _setGap(double value) => setState(() {
    if (_byHand) {
      final by = (_size + value) / (_size + _gap);
      _spots = [for (final one in _spots) one.but(at: Offset(one.at.dx * by, one.at.dy))];
      _repeat *= by;
    }
    _gap = value;
  });

  Future<void> _keep() async {
    await tagsTyped(context);
    await widget.editor.shelf.keepWashi(_made);
    await widget.editor.shelf.retag(_rollTag(_id), _tags);
    drawnAgain++;
    if (mounted) Navigator.pop(context, _id);
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
  );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Row(
      children: [
        SizedBox(
          width: 72,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          ),
        ),
        Expanded(
          child: Semantics(
            label: label,
            child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final all = [for (final cut in editor.shelf.stickers.reversed) cut.id, ...allStickers];
    final one = _one;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Your own washi'))),
      body: SafeArea(
        child: Column(
          children: [
            ColoredBox(
              color: _table(context),
              child: ListenableBuilder(
                listenable: editor,
                builder: (_, _) => _WashiStrip(
                  _made,
                  pictures: editor.picture,
                  chosen: _chosen,
                  onChosen: (index) => setState(() {
                    if (index != null) _takeOver();
                    _chosen = index;
                  }),
                  onChange: _change,
                ),
              ),
            ),
            if (_pictures.isNotEmpty)
              SizedBox(
                height: 56,
                child: one == null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Text(
                            tr(
                              'Drag a sticker on the tape, over its edge too. Two fingers size it.',
                            ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                        ),
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: _row([
                              _Pill(
                                icon: Icons.copy_rounded,
                                spoken: tr('Duplicate'),
                                field: true,
                                onTap: _spots.length < _mostSpots ? _copy : null,
                              ),
                              _Pill(
                                icon: Icons.delete_outline_rounded,
                                spoken: tr('Take off'),
                                field: true,
                                onTap: _drop,
                              ),
                              // Where half of it is on the tape.
                              for (final (icon, label, y) in [
                                (Icons.vertical_align_top_rounded, tr('Half over the top'), -0.5),
                                (Icons.vertical_align_center_rounded, tr('In the middle'), 0.0),
                                (
                                  Icons.vertical_align_bottom_rounded,
                                  tr('Half over the bottom'),
                                  0.5,
                                ),
                              ])
                                _Pill(
                                  icon: icon,
                                  spoken: label,
                                  on: one.at.dy == y,
                                  field: true,
                                  onTap: () => _change((one) => one.but(at: Offset(one.at.dx, y))),
                                ),
                            ]),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: _Pill(
                              icon: Icons.check_rounded,
                              spoken: tr('Done'),
                              field: true,
                              onTap: () => setState(() => _chosen = null),
                            ),
                          ),
                        ],
                      ),
              ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (one != null) ...[
                          _slider(tr('Size'), one.size, WashiSpot.least, WashiSpot.most, _setSize),
                          _slider(
                            tr('Turn'),
                            one.turn,
                            -math.pi,
                            math.pi,
                            // Straight again is easy to find.
                            (turn) => _change((one) => one.but(turn: turn.abs() < 0.09 ? 0 : turn)),
                          ),
                        ] else ...[
                          _title(tr('Colour of the tape')),
                          _ColorRow(
                            chosen: _color,
                            onColor: (color) => setState(() => _color = color),
                          ),
                          _title(tr('Arrangement')),
                          _row([
                            if (_spots.isNotEmpty)
                              _Pill(
                                label: tr('My own way'),
                                on: _byHand,
                                field: true,
                                onTap: () => setState(() => _byHand = true),
                              ),
                            for (final (lay, label) in [
                              (Lay.straight, tr('Straight')),
                              (Lay.zigzag, tr('Up and down')),
                              (Lay.tilted, tr('Tilted')),
                            ])
                              _Pill(
                                label: label,
                                on: !_byHand && _lay == lay,
                                field: true,
                                onTap: () => setState(() {
                                  _lay = lay;
                                  _byHand = false;
                                }),
                              ),
                          ]),
                          _slider(tr('Size'), _size, 0.4, 1, _setSize),
                          _slider(tr('Space'), _gap, 0, 1.2, _setGap),
                        ],
                        TagSpot(
                          tags: _tags,
                          known: editor.shelf.knownTags,
                          onChanged: (tags) => setState(() => _tags = tags),
                        ),
                        _title(
                          tr('Pick stickers, mix them if you like ({count}/{most})', {
                            'count': _pictures.length,
                            'most': _most,
                          }),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 70,
                      ),
                      itemCount: all.length,
                      itemBuilder: (context, index) {
                        final on = _pictures.contains(all[index]);
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: on
                                ? Border.all(
                                    color: Theme.of(context).colorScheme.primary,
                                    width: 2.5,
                                  )
                                : null,
                          ),
                          child: _StickerPick(editor, all[index], onTap: () => _toggle(all[index])),
                        );
                      },
                    ),
                  ),
                  const SliverPadding(padding: EdgeInsets.only(bottom: 16)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                onPressed: _pictures.isEmpty ? null : _keep,
                child: Text(tr('Keep this washi')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The washi being made, large, going on past both sides of the screen. A finger on a sticker
/// has that one, in every repeat of the pattern at once; beside them it moves the strip along.
class _WashiStrip extends StatefulWidget {
  const _WashiStrip(
    this.made, {
    required this.pictures,
    required this.chosen,
    required this.onChosen,
    required this.onChange,
  });

  final OwnWashi made;
  final Pictures pictures;
  final int? chosen;
  final ValueChanged<int?> onChosen;
  final void Function(WashiSpot Function(WashiSpot one) to) onChange;

  static const height = 172.0;

  /// Of the tape on the screen.
  static const wide = 92.0;

  @override
  State<_WashiStrip> createState() => _WashiStripState();
}

class _WashiStripState extends State<_WashiStrip> {
  /// How far the strip was moved along, in widths of it.
  double _along = 0;

  /// The repeat that's under the finger.
  int _round = 0;

  WashiSpot? _before;

  /// How far across it was last, to feel it when it comes to a line.
  double? _across;
  double _alongBefore = 0;
  Offset _from = Offset.zero;

  /// Where the finger came down: a drag is only known to be one some way further.
  Offset _down = Offset.zero;

  /// One of two fingers is up: the other is on its way, and moves nothing anymore.
  bool _lifting = false;

  Offset _onTape(Offset at) => Offset(
    at.dx / _WashiStrip.wide + _along,
    (at.dy - _WashiStrip.height / 2) / _WashiStrip.wide,
  );

  /// The sticker at [at], the one on top first, and in which repeat.
  (int, int)? _under(Offset at) {
    final (:spots, :repeat) = widget.made.laid;
    if (spots.isEmpty) return null;
    final point = _onTape(at);
    bool hit(int index, int round) {
      final one = spots[index];
      // Small ones are as easy to take as others.
      final reach = math.max(one.size / 2, 0.22);
      return (point - one.at - Offset(round * repeat, 0)).distance < reach;
    }

    final near = (point.dx / repeat).floor();
    for (final index in [?widget.chosen, for (var i = spots.length - 1; i >= 0; i--) i]) {
      if (index >= spots.length) continue;
      for (var round = near + 2; round >= near - 2; round--) {
        if (hit(index, round)) return (index, round);
      }
    }
    return null;
  }

  void _start(ScaleStartDetails at) {
    _from = at.pointerCount > 1 ? at.localFocalPoint : _down;
    _alongBefore = _along;
    _before = null;
    if (_lifting) return;
    // A second finger may come down anywhere: it's still for the one that's chosen.
    if (at.pointerCount > 1 && widget.chosen != null && widget.made.byHand) {
      _before = widget.made.spots[widget.chosen!];
      return;
    }
    final found = _under(_from);
    if (found == null) return;
    final (index, round) = found;
    _before = widget.made.laid.spots[index];
    _across = _before!.at.dy;
    _round = round;
    if (widget.chosen != index || !widget.made.byHand) widget.onChosen(index);
  }

  void _update(ScaleUpdateDetails at) {
    if (_lifting) return;
    final by = (at.localFocalPoint - _from) / _WashiStrip.wide;
    final before = _before;
    if (before == null) {
      setState(() => _along = _alongBefore - by.dx);
      return;
    }
    // It stays put in the middle and where half of it is cut off.
    var y = before.at.dy + by.dy;
    for (final line in const [-0.5, 0.0, 0.5]) {
      if ((y - line).abs() < 0.045) {
        if (_across != line) unawaited(HapticFeedback.selectionClick());
        y = line;
      }
    }
    _across = y;
    widget.onChange(
      (one) => one.but(
        at: Offset(before.at.dx + by.dx, y),
        size: at.pointerCount > 1 ? before.size * at.scale : null,
        turn: at.pointerCount > 1 ? before.turn + at.rotation : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Your own washi'),
    child: Listener(
      onPointerDown: (at) => _down = at.localPosition,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTapUp: (at) {
          final found = _under(at.localPosition);
          _round = found?.$2 ?? _round;
          widget.onChosen(found?.$1);
        },
        onScaleStart: _start,
        onScaleUpdate: _update,
        onScaleEnd: (at) => _lifting = at.pointerCount > 0,
        child: ClipRect(
          child: CustomPaint(
            size: const Size(double.infinity, _WashiStrip.height),
            painter: _StripPainter(
              widget.made,
              widget.pictures,
              along: _along,
              chosen: widget.made.byHand ? widget.chosen : null,
              round: _round,
            ),
          ),
        ),
      ),
    ),
  );
}

class _StripPainter extends CustomPainter {
  const _StripPainter(
    this.made,
    this.pictures, {
    required this.along,
    required this.chosen,
    required this.round,
  });

  final OwnWashi made;
  final Pictures pictures;
  final double along;
  final int? chosen;
  final int round;

  @override
  void paint(Canvas canvas, Size size) {
    // It isn't on the shelf yet, or looks different there.
    final before = ownWashi[made.id];
    ownWashi[made.id] = made;
    const wide = 15.0;
    const scale = _WashiStrip.wide / wide;
    final repeat = made.laid.repeat;
    // It begins some whole repeats before the screen, so the pattern is where it was.
    final first = repeat <= 0 ? along.floorToDouble() - 1 : ((along / repeat).floor() - 1) * repeat;
    final (from, to) = ((first - along) * wide, size.width / scale + wide * 2);
    canvas
      ..save()
      ..translate(0, size.height / 2)
      ..scale(scale);
    paintTape(
      canvas,
      Tape(id: 'made', roll: made.id, width: wide, seed: 7, line: [Offset(from, 0), Offset(to, 0)]),
      pictures,
    );
    if (chosen case final chosen? when chosen < made.spots.length) {
      final one = made.spots[chosen];
      canvas.translate((one.at.dx + round * repeat - along) * wide, one.at.dy * wide);
      // All of it, to see what's beyond the edge.
      canvas.saveLayer(null, Paint()..color = const Color(0x66FFFFFF));
      paintSpot(canvas, one, wide, pictures);
      canvas
        ..restore()
        ..drawCircle(
          Offset.zero,
          one.size * wide * 0.58,
          Paint()
            ..color = const Color(0xFF84492A)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.4,
        );
    }
    canvas.restore();
    before == null ? ownWashi.remove(made.id) : ownWashi[made.id] = before;
  }

  @override
  bool shouldRepaint(_StripPainter old) => true;
}
