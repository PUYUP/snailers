part of 'canvas_page.dart';

/// What is worked on: the tape itself, or what's put on it.
enum _Part { tape, shapes, stickers }

/// Making washi: plain, with a print all over, and with stickers and shapes. Those lie in a row by themselves, or each is put once on the
/// piece at the top, where a finger moves, sizes and turns it. That piece comes again and again.
class _WashiMaker extends StatefulWidget {
  const _WashiMaker(this.editor, {this.old});

  final CanvasEditor editor;
  final OwnWashi? old;

  @override
  State<_WashiMaker> createState() => _WashiMakerState();
}

class _WashiMakerState extends State<_WashiMaker> {
  static const _most = 8;

  /// On one piece, put there by hand.
  static const _mostSpots = 24;

  late final String _id = widget.old?.id ?? 'own_${freshId()}';
  late Color _color = widget.old?.color ?? const Color(0xFFFFE5A6);
  late final List<String> _pictures = [...?widget.old?.pictures];
  late double _size = widget.old?.size ?? 0.8;
  late double _gap = widget.old?.gap ?? 0.15;
  late Lay _lay = widget.old?.lay ?? Lay.straight;
  late List<String> _tags = [...?widget.editor.shelf.tags[_rollTag(_id)]];

  /// Where someone put the stickers, also while a ready arrangement is looked at again.
  late List<WashiSpot> _spots = [
    for (final one in widget.old?.spots ?? const <WashiSpot>[]) one.kept,
  ];
  late bool _byHand = widget.old?.byHand ?? false;
  int? _chosen;
  _Part _part = _Part.tape;

  late WashiPrint? _print = widget.old?.print;

  /// Which of the colours of the print is being changed.
  int _tone = 0;
  Color _shapeColor = _colors[1];

  /// What's on it, each once.
  List<String> get _used => _byHand ? {for (final one in _spots) one.picture}.toList() : _pictures;

  OwnWashi get _made => OwnWashi(
    id: _id,
    color: _color,
    pictures: _used,
    size: _size,
    gap: _gap,
    lay: _lay,
    spots: _byHand ? _spots : const [],
    print: _print,
  );

  WashiSpot? get _one => _byHand && _chosen != null ? _spots.elementAtOrNull(_chosen!) : null;

  /// From here on each sticker is there once in a piece, where a finger puts it.
  void _takeOver() => setState(() {
    if (_byHand) return;
    _byHand = true;
    if (_spots.isEmpty) {
      for (final id in _pictures) {
        _put(id);
      }
    }
    _chosen = null;
  });

  void _lie(Lay lay) => setState(() {
    if (_pictures.isEmpty) _pictures.addAll(_used.take(_most));
    _lay = lay;
    _byHand = false;
    _chosen = null;
  });

  /// One more on the piece, at the first place where there's room.
  void _put(String id) {
    var at = 0.5;
    while (_spots.any((one) => (one.at.dx - at).abs() < 0.85)) {
      at += 0.1;
    }
    // Full: on top of the others, in the middle.
    if (at > WashiSpot.piece - 0.4) at = WashiSpot.piece / 2;
    _spots = [..._spots, WashiSpot(id, Offset(at, 0)).kept];
    _chosen = _spots.length - 1;
  }

  void _pick(String id) => setState(() {
    if (_byHand) {
      if (_spots.length < _mostSpots) _put(id);
    } else if (!_pictures.remove(id) && _pictures.length < _most) {
      _pictures.add(id);
    }
  });

  void _weave(Weave? weave) => setState(() {
    if (weave == null) {
      _print = null;
      _tone = 0;
    } else {
      _print = _print?.but(weave: weave) ?? WashiPrint(weave, [_colors[1]]);
    }
  });

  void _tint(Color color) => setState(() {
    _print = _print!.but(
      colors: [for (final (at, one) in _print!.colors.indexed) at == _tone ? color : one],
    );
  });

  void _moreTones() => setState(() {
    final colors = _print!.colors;
    // Ones that go together, but aren't like each other.
    final next = [
      for (final at in const [1, 8, 5, 3, 9, 7]) _colors[at],
    ].firstWhere((one) => !colors.contains(one) && one != _color);
    _print = _print!.but(colors: [...colors, next]);
    _tone = colors.length;
  });

  void _lessTones() => setState(() {
    _print = _print!.but(colors: [..._print!.colors]..removeAt(_tone));
    _tone = 0;
  });

  List<Widget> _printing() => [
    _title(tr('Pattern')),
    _row([
      for (final (weave, label) in [
        (null, tr('Plain')),
        (Weave.checks, tr('Checks')),
        (Weave.gingham, tr('Gingham')),
        (Weave.grid, tr('Grid')),
        (Weave.stripes, tr('Stripes')),
        (Weave.lines, tr('Long stripes')),
        (Weave.slanted, tr('Slanted')),
        (Weave.dots, tr('Dots')),
        (Weave.triangles, tr('Triangles')),
      ])
        _Pill(label: label, on: _print?.weave == weave, field: true, onTap: () => _weave(weave)),
    ]),
    if (_print case final print?) ...[
      _row([
        for (final (at, color) in print.colors.indexed)
          _Tone(
            color,
            label: tr('Colour {number}', {'number': at + 1}),
            on: at == _tone,
            onTap: () => setState(() => _tone = at),
          ),
        if (print.colors.length < WashiPrint.mostColors)
          _Pill(
            icon: Icons.add_rounded,
            spoken: tr('One more colour'),
            field: true,
            onTap: _moreTones,
          ),
        if (print.colors.length > 1)
          _Pill(
            icon: Icons.delete_outline_rounded,
            spoken: tr('Take this colour out'),
            field: true,
            onTap: _lessTones,
          ),
      ]),
      _ColorRow(chosen: print.colors[_tone], onColor: _tint),
      // The more of them, the smaller.
      _slider(
        tr('Size'),
        (WashiPrint.mostRows + 1 - print.rows).toDouble(),
        1,
        WashiPrint.mostRows.toDouble(),
        (size) => setState(() {
          _print = print.but(rows: WashiPrint.mostRows + 1 - size.round());
        }),
      ),
    ],
  ];

  List<Widget> _shapes() {
    final full = _byHand ? _spots.length >= _mostSpots : _pictures.length >= _most;
    return [
      // The one that's chosen has a row of its own, which is for the next one as well.
      if (_one == null || shapeOf(_one!.picture) == null)
        _ColorRow(chosen: _shapeColor, onColor: (color) => setState(() => _shapeColor = color)),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            // Those in the row already come off with a tap, whatever colour is chosen now.
            if (!_byHand)
              for (final id in _pictures.where((id) => shapeOf(id) != null))
                Semantics(
                  button: true,
                  label: tr('Take off'),
                  excludeSemantics: true,
                  onTap: () => _pick(id),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _pick(id),
                    child: Container(
                      width: 52,
                      height: 52,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2.5,
                        ),
                      ),
                      child: CustomPaint(painter: _ShapePainter(id)),
                    ),
                  ),
                ),
            for (final form in FrameForm.values)
              Semantics(
                button: true,
                label: formLabel(form),
                excludeSemantics: true,
                onTap: full ? null : () => _shape(form),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: full ? null : () => _shape(form),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: CustomPaint(
                      size: const Size.square(36),
                      painter: _ShapePainter(shapeId(form, _shapeColor)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  void _shape(FrameForm form) {
    final id = shapeId(form, _shapeColor);
    // Again in the same colour: it's there already.
    if (_byHand || !_pictures.contains(id)) _pick(id);
  }

  void _change(WashiSpot Function(WashiSpot one) to) => setState(() {
    final at = _chosen!;
    _spots = [for (final (index, one) in _spots.indexed) index == at ? to(one).kept : one];
  });

  void _copy() => setState(() {
    final one = _one!;
    _spots = [..._spots, one.but(at: one.at + Offset(one.size * 0.6, 0)).kept];
    _chosen = _spots.length - 1;
  });

  void _drop() => setState(() {
    _spots = [..._spots]..removeAt(_chosen!);
    _chosen = null;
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
    final used = _used;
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
                  byHand: _byHand,
                  pictures: editor.picture,
                  chosen: _chosen,
                  onChosen: (index) => setState(() => _chosen = index),
                  onChange: _change,
                ),
              ),
            ),
            if (_used.isNotEmpty)
              SizedBox(
                height: 56,
                child: one == null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Text(
                            _byHand
                                ? tr(
                                    'Drag a sticker on the tape, over its edge too. Two fingers size it.',
                                  )
                                : tr('To put each sticker where you want it, choose My own way.'),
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
            const SizedBox(height: 8),
            _row([
              for (final (part, label) in [
                (_Part.tape, tr('Tape')),
                (_Part.shapes, tr('Shapes')),
                (_Part.stickers, tr('Stickers')),
              ])
                _Pill(
                  label: label,
                  on: _part == part,
                  field: true,
                  onTap: () => setState(() {
                    _part = part;
                    _chosen = null;
                  }),
                ),
            ]),
            Expanded(
              child: CustomScrollView(
                key: ValueKey(_part),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (one != null) ...[
                          _slider(
                            tr('Size'),
                            one.size,
                            WashiSpot.least,
                            WashiSpot.most,
                            (size) => _change((one) => one.but(size: size)),
                          ),
                          _slider(
                            tr('Turn'),
                            one.turn,
                            -math.pi,
                            math.pi,
                            // Straight again is easy to find.
                            (turn) => _change((one) => one.but(turn: turn.abs() < 0.09 ? 0 : turn)),
                          ),
                          if (shapeOf(one.picture) case (final form, final color)?)
                            _ColorRow(
                              chosen: color,
                              onColor: (color) {
                                _shapeColor = color;
                                _change(
                                  (one) => WashiSpot(
                                    shapeId(form, color),
                                    one.at,
                                    size: one.size,
                                    turn: one.turn,
                                  ),
                                );
                              },
                            ),
                        ] else if (_part == _Part.tape) ...[
                          _title(tr('Colour of the tape')),
                          _ColorRow(
                            chosen: _color,
                            onColor: (color) => setState(() => _color = color),
                          ),
                          ..._printing(),
                          TagSpot(
                            tags: _tags,
                            known: editor.shelf.knownTags,
                            onChanged: (tags) => setState(() => _tags = tags),
                          ),
                        ] else ...[
                          _title(tr('Arrangement')),
                          _row([
                            _Pill(
                              label: tr('My own way'),
                              on: _byHand,
                              field: true,
                              onTap: _takeOver,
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
                                onTap: () => _lie(lay),
                              ),
                          ]),
                          if (!_byHand && used.isNotEmpty) ...[
                            _slider(tr('Size'), _size, 0.4, 1, (size) {
                              setState(() => _size = size);
                            }),
                            _slider(tr('Space'), _gap, 0, 1.2, (gap) {
                              setState(() => _gap = gap);
                            }),
                          ],
                        ],
                        if (_part != _Part.tape)
                          _title(
                            _byHand
                                ? tr('Each tap puts one on the tape ({count}/{most})', {
                                    'count': _spots.length,
                                    'most': _mostSpots,
                                  })
                                : _part == _Part.shapes
                                ? tr('Pick shapes, each in a colour you like ({count}/{most})', {
                                    'count': _pictures.length,
                                    'most': _most,
                                  })
                                : tr('Pick stickers, mix them if you like ({count}/{most})', {
                                    'count': _pictures.length,
                                    'most': _most,
                                  }),
                          ),
                        if (_part == _Part.shapes) ..._shapes(),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                  if (_part == _Part.stickers)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      sliver: SliverGrid.builder(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 70,
                        ),
                        itemCount: all.length,
                        itemBuilder: (context, index) {
                          final on = used.contains(all[index]);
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
                            child: _StickerPick(editor, all[index], onTap: () => _pick(all[index])),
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
              child: FilledButton(onPressed: _keep, child: Text(tr('Keep this washi'))),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the colours of a print.
class _Tone extends StatelessWidget {
  const _Tone(this.color, {required this.label, required this.on, required this.onTap});

  final Color color;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: on ? Theme.of(context).colorScheme.primary : const Color(0x00000000),
            width: 2.5,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: const Color(0x33321E0A)),
          ),
        ),
      ),
    ),
  );
}

class _ShapePainter extends CustomPainter {
  const _ShapePainter(this.id);

  final String id;

  @override
  void paint(Canvas canvas, Size size) {
    final (form, color) = shapeOf(id)!;
    canvas.translate(size.width / 2, size.height / 2);
    paintShape(canvas, form, color, size.shortestSide);
  }

  @override
  bool shouldRepaint(_ShapePainter old) => old.id != id;
}

/// The washi being made, large. By itself it goes on past both sides of the screen, and can be
/// moved along; by hand it's one piece, and a finger on a sticker has that one.
class _WashiStrip extends StatefulWidget {
  const _WashiStrip(
    this.made, {
    required this.byHand,
    required this.pictures,
    required this.chosen,
    required this.onChosen,
    required this.onChange,
  });

  final OwnWashi made;

  /// Also while nothing is on it yet.
  final bool byHand;
  final Pictures pictures;
  final int? chosen;
  final ValueChanged<int?> onChosen;
  final void Function(WashiSpot Function(WashiSpot one) to) onChange;

  static const height = 172.0;

  /// Of the tape on a screen of [width]: a whole piece fits, and some of those beside it.
  static double wideOn(double width) => math.min(92, width / (WashiSpot.piece + 0.3));

  /// Where the screen begins when the piece is in the middle, in widths of the tape.
  static double beforePiece(double width) => (WashiSpot.piece - width / wideOn(width)) / 2;

  @override
  State<_WashiStrip> createState() => _WashiStripState();
}

class _WashiStripState extends State<_WashiStrip> {
  /// How far one that lies by itself was moved along, in widths of it.
  double _moved = 0;
  double get _along => widget.byHand ? _WashiStrip.beforePiece(context.size!.width) : _moved;
  double get _wide => _WashiStrip.wideOn(context.size!.width);

  WashiSpot? _before;

  /// How far across it was last, to feel it when it comes to a line.
  double? _across;
  double _alongBefore = 0;
  Offset _from = Offset.zero;

  /// Where the finger came down: a drag is only known to be one some way further.
  Offset _down = Offset.zero;

  /// One of two fingers is up: the other is on its way, and moves nothing anymore.
  bool _lifting = false;

  Offset _onTape(Offset at) =>
      Offset(at.dx / _wide + _along, (at.dy - _WashiStrip.height / 2) / _wide);

  /// The sticker at [at], the one on top first.
  int? _under(Offset at) {
    final spots = widget.made.spots;
    final point = _onTape(at);
    for (final index in [?widget.chosen, for (var i = spots.length - 1; i >= 0; i--) i]) {
      final one = spots.elementAtOrNull(index);
      // Small ones are as easy to take as others.
      if (one != null && (point - one.at).distance < math.max(one.size / 2, 0.22)) return index;
    }
    return null;
  }

  void _start(ScaleStartDetails at) {
    _from = at.pointerCount > 1 ? at.localFocalPoint : _down;
    _alongBefore = _moved;
    _before = null;
    if (_lifting) return;
    // A second finger may come down anywhere: it's still for the one that's chosen.
    if (at.pointerCount > 1 && widget.chosen != null) {
      _before = widget.made.spots.elementAtOrNull(widget.chosen!);
      return;
    }
    final found = _under(_from);
    if (found == null) return;
    _before = widget.made.spots[found];
    _across = _before!.at.dy;
    if (widget.chosen != found) widget.onChosen(found);
  }

  void _update(ScaleUpdateDetails at) {
    if (_lifting) return;
    final by = (at.localFocalPoint - _from) / _wide;
    final before = _before;
    if (before == null) {
      if (!widget.byHand) setState(() => _moved = _alongBefore - by.dx);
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
        onTapUp: (at) => widget.onChosen(_under(at.localPosition)),
        onScaleStart: _start,
        onScaleUpdate: _update,
        onScaleEnd: (at) => _lifting = at.pointerCount > 0,
        child: ClipRect(
          child: CustomPaint(
            size: const Size(double.infinity, _WashiStrip.height),
            painter: _StripPainter(
              widget.made,
              widget.pictures,
              moved: _moved,
              byHand: widget.byHand,
              chosen: widget.chosen,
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
    required this.moved,
    required this.byHand,
    required this.chosen,
  });

  final OwnWashi made;
  final Pictures pictures;
  final double moved;
  final bool byHand;
  final int? chosen;

  @override
  void paint(Canvas canvas, Size size) {
    // It isn't on the shelf yet, or looks different there.
    final before = ownWashi[made.id];
    const wide = 15.0;
    final scale = _WashiStrip.wideOn(size.width) / wide;
    final along = byHand ? _WashiStrip.beforePiece(size.width) : moved;
    final repeat = byHand ? WashiSpot.piece : made.laid.repeat;
    // It begins some whole repeats before the screen, so the pattern is where it was.
    final first = repeat <= 0 ? along.floorToDouble() - 1 : ((along / repeat).floor() - 1) * repeat;
    ownWashi[made.id] = made.shiftedBy(first);
    final from = (first - along) * wide;
    final to = size.width / scale + wide * 2;
    canvas
      ..save()
      ..translate(0, size.height / 2)
      ..scale(scale);
    paintTape(
      canvas,
      Tape(id: 'made', roll: made.id, width: wide, seed: 7, line: [Offset(from, 0), Offset(to, 0)]),
      pictures,
    );
    if (byHand) _paintPiece(canvas, along, wide);
    if (chosen case final chosen? when chosen < made.spots.length) {
      final one = made.spots[chosen];
      canvas.translate((one.at.dx - along) * wide, one.at.dy * wide);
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

  /// Where the piece ends on both sides, with the same one again beyond it, less bright.
  void _paintPiece(Canvas canvas, double along, double wide) {
    final ink = Paint()
      ..color = const Color(0xFF84492A)
      ..strokeWidth = 0.35;
    for (final (at, out) in [(0.0, -1), (WashiSpot.piece, 1)]) {
      final x = (at - along) * wide;
      final beyond = Rect.fromPoints(Offset(x, -wide * 2), Offset(x + out * 40 * wide, wide * 2));
      canvas.drawRect(beyond, Paint()..color = const Color(0x99FFFFFF));
      for (var y = -wide / 2 - 2; y < wide / 2 + 2; y += 2) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 1.1), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) => true;
}
