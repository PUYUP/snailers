part of 'canvas_page.dart';

/// A new book, or another cover for one there is: its name, colour, a photo or a pattern, and
/// a sticker on it. Gives the book, once it's kept.
class _BookPage extends ConsumerStatefulWidget {
  const _BookPage(this.editor, {this.old});

  final CanvasEditor editor;
  final Book? old;

  @override
  ConsumerState<_BookPage> createState() => _BookPageState();
}

class _BookPageState extends ConsumerState<_BookPage> with _Makers {
  late final _name = TextEditingController(text: widget.old?.name);
  late BookSize _size = widget.old?.size ?? BookSize.a5;
  late Cover _cover = widget.old?.cover ?? Cover(color: _covers[1]);

  /// The whole photo, to move about; [_bytes] is its file, if it's a new one.
  ui.Image? _image;
  Uint8List? _bytes;
  bool _moved = false;
  double _zoom = 1;
  Offset _middle = const Offset(0.5, 0.5);
  (double, Offset, Offset) _began = (1, Offset.zero, Offset.zero);
  bool _busy = false;

  /// At hand; they stay where they are when one is picked.
  late final List<String> _stickers = _front([
    for (final one in _maker.shelf.stickers.reversed) one.id,
    ...allStickers,
  ], {?_cover.sticker, ..._maker.recentStickers}.toList());

  @override
  CanvasEditor get _maker => widget.editor;

  @override
  void initState() {
    super.initState();
    if (_cover.source case final source?) unawaited(_again(source));
  }

  @override
  void dispose() {
    _name.dispose();
    _image?.dispose();
    super.dispose();
  }

  Size get _dots => Size(_image!.width.toDouble(), _image!.height.toDouble());
  Rect get _part => paperPart(_dots, _size.page, zoom: _zoom, middle: _middle);

  Future<ui.Image> _decoded(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1300);
    final photo = (await codec.getNextFrame()).image;
    codec.dispose();
    return photo;
  }

  /// The photo that's on it already, where it was left.
  Future<void> _again(String source) async {
    try {
      final photo = await _decoded(await _maker.shelf.stickerFile(source).readAsBytes());
      // Another one was picked in the meantime.
      if (!mounted || _cover.source != source || _image != null) return photo.dispose();
      setState(() {
        _image = photo;
        _zoom = 1;
        _zoom = (_part.width / (_cover.part.width * photo.width)).clamp(1.0, 6.0);
        _middle = _cover.part.center;
      });
    } on Object {
      // The cover as it was made is still there.
    }
  }

  Future<void> _pick() async {
    final file = await pickItemPhoto(context);
    if (file == null || !mounted) return;
    try {
      final bytes = await file.readAsBytes();
      final photo = await _decoded(bytes);
      if (!mounted) return photo.dispose();
      final before = _image;
      setState(() {
        _image = photo;
        _bytes = bytes;
        _zoom = 1;
        _middle = const Offset(0.5, 0.5);
      });
      before?.dispose();
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('This photo can’t be opened.'))));
    }
  }

  void _bare() {
    final before = _image;
    setState(() {
      _image = null;
      _bytes = null;
      _cover = _cover.withoutPhoto();
    });
    before?.dispose();
  }

  bool get _hasPhoto => _image != null || _cover.photo != null;

  /// The photo as it's seen on the cover, kept apart: so the shelf needn't open the whole one.
  Future<Cover> _printed() async {
    final photo = _image;
    if (photo == null || (_bytes == null && !_moved)) return _cover;
    final shelf = _maker.shelf;
    final part = _part;
    const wide = 700;
    final high = (wide * _size.height / _size.width).round();
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      photo,
      part,
      Rect.fromLTWH(0, 0, wide.toDouble(), high.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final drawn = recorder.endRecording();
    final image = await drawn.toImage(wide, high);
    drawn.dispose();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final source = switch (_bytes) {
      final bytes? => await shelf.addCover(bytes),
      null => _cover.source!,
    };
    return _cover.withPhoto(
      await shelf.addCover(png!.buffer.asUint8List()),
      source: source,
      part: Rect.fromLTRB(
        part.left / photo.width,
        part.top / photo.height,
        part.right / photo.width,
        part.bottom / photo.height,
      ),
    );
  }

  Future<void> _keep() async {
    if (_busy) return;
    setState(() => _busy = true);
    final typed = _name.text.trim();
    try {
      final cover = await _printed();
      final Book book;
      if (widget.old case final old?) {
        book = old;
        await _maker.shelf.dress(old, name: typed.isEmpty ? old.name : typed, cover: cover);
      } else {
        book = Book(
          id: freshId(),
          name: typed.isEmpty ? tr('New journal') : typed,
          size: _size,
          cover: cover,
          pages: [freshId()],
        );
        await _maker.shelf.addBook(book);
      }
      if (mounted) Navigator.pop(context, book);
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('That didn’t work. Try again in a moment.'))));
    }
  }

  void _wear(String? sticker) {
    if (sticker != null) _picked(_maker.recentStickers, sticker);
    setState(() {
      // One from all there are.
      if (sticker != null && !_stickers.contains(sticker)) _stickers.insert(0, sticker);
      _cover = _cover.withSticker(sticker, scattered: _cover.scattered);
    });
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
  );

  Widget _preview(double high) {
    final scale = math.min(high / _size.height, 230 / _size.width);
    return Center(
      child: GestureDetector(
        onScaleStart: _image == null
            ? null
            : (at) => _began = (_zoom, _part.center, at.localFocalPoint),
        onScaleUpdate: _image == null
            ? null
            : (at) => setState(() {
                final (zoom, middle, from) = _began;
                _moved = true;
                _zoom = (zoom * at.scale).clamp(1.0, 6.0);
                final dots = _part.width / (_size.width * scale);
                final to = middle - (at.localFocalPoint - from) * dots;
                _middle = Offset(to.dx / _dots.width, to.dy / _dots.height);
              }),
        child: ListenableBuilder(
          listenable: _name,
          builder: (_, _) => _Cover(
            _maker,
            Book(
              id: '',
              name: _name.text.trim().isEmpty ? tr('New journal') : _name.text,
              size: _size,
              cover: _cover,
              pages: const [],
            ),
            scale: scale,
            named: true,
            photo: _image,
            part: _image == null ? null : _part,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editor = _maker;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      appBar: AppBar(title: Text(widget.old == null ? tr('New book') : tr('Edit the book'))),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              color: _table(context),
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  _preview(typing ? 110 : 250),
                  if (_image != null && !typing)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        tr('Drag or pinch to choose the part.'),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 12, bottom: 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: TextField(
                      controller: _name,
                      maxLength: 24,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: tr('Name of the book'),
                        counterText: '',
                      ),
                    ),
                  ),
                  // The pages are laid out for the size it has.
                  if (widget.old == null) ...[
                    _title(tr('Size')),
                    _row([
                      for (final size in BookSize.values)
                        _Pill(
                          label: size.label,
                          on: size == _size,
                          field: true,
                          onTap: () => setState(() => _size = size),
                        ),
                    ], inset: 20),
                  ],
                  _title(tr('Colour of the cover')),
                  _ColorRow(
                    colors: _covers,
                    chosen: _cover.color,
                    onColor: (color) => setState(() => _cover = _cover.withColor(color)),
                  ),
                  _title(tr('Photo')),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _pick,
                          icon: const Icon(Icons.add_a_photo_outlined),
                          label: Text(_hasPhoto ? tr('Other photo') : tr('Photo on the cover')),
                        ),
                        if (_hasPhoto)
                          TextButton(
                            onPressed: _busy ? null : _bare,
                            child: Text(tr('Remove photo')),
                          ),
                      ],
                    ),
                  ),
                  if (!_hasPhoto) ...[
                    _title(tr('Pattern')),
                    _row([
                      for (final (print, label) in [
                        (CoverPrint.none, tr('Plain')),
                        (CoverPrint.dots, tr('Dots')),
                        (CoverPrint.stripes, tr('Stripes')),
                        (CoverPrint.checks, tr('Checks')),
                      ])
                        _Pill(
                          label: label,
                          on: print == _cover.print,
                          field: true,
                          onTap: () => setState(() => _cover = _cover.withPrint(print)),
                        ),
                    ], inset: 20),
                  ],
                  _title(tr('Sticker')),
                  _row(
                    [
                      _Pill(
                        label: tr('None'),
                        on: _cover.sticker == null,
                        field: true,
                        onTap: () => _wear(null),
                      ),
                      for (final id in _stickers)
                        Container(
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: id == _cover.sticker
                                ? Border.all(
                                    color: Theme.of(context).colorScheme.primary,
                                    width: 2.5,
                                  )
                                : null,
                          ),
                          child: _StickerPick(editor, id, onTap: () => _wear(id)),
                        ),
                      _More(
                        onTap: () => _sheet(
                          (context) => _allStickers(
                            editor,
                            onSticker: (id) {
                              Navigator.pop(context);
                              _wear(id);
                            },
                          ),
                        ),
                      ),
                    ],
                    height: 84,
                    inset: 20,
                  ),
                  if (_cover.sticker != null)
                    _row([
                      for (final (scattered, label) in [
                        (false, tr('One large')),
                        (true, tr('All over')),
                      ])
                        _Pill(
                          label: label,
                          on: scattered == _cover.scattered,
                          field: true,
                          onTap: () => setState(
                            () => _cover = _cover.withSticker(_cover.sticker, scattered: scattered),
                          ),
                        ),
                    ], inset: 20),
                  SwitchListTile(
                    contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    title: Text(tr('Name on the cover')),
                    value: _cover.named,
                    onChanged: (named) => setState(() => _cover = _cover.withName(named)),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _keep,
                  child: Text(widget.old == null ? tr('Make the book') : tr('Keep')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A book from the front; [scale] is points to a millimetre.
class _Cover extends StatelessWidget {
  const _Cover(
    this.editor,
    this.book, {
    this.scale = 0.44,
    this.named = false,
    this.photo,
    this.part,
  });

  final CanvasEditor editor;
  final Book book;
  final double scale;

  /// Large enough for its name to be read.
  final bool named;

  /// While it's being made: the whole photo, and the part of it that's on the cover.
  final ui.Image? photo;
  final Rect? part;

  @override
  Widget build(BuildContext context) {
    final cover = book.cover;
    final (w, h) = (book.size.width * scale, book.size.height * scale);
    final hasPhoto = photo != null || cover.photo != null;
    // A photo leaves the spine in the colour of the book.
    final spine = hasPhoto ? w * 0.1 : 0.0;
    return Container(
      width: w,
      height: h,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cover.color,
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(3),
          right: Radius.circular(7),
        ),
        boxShadow: const [BoxShadow(color: Color(0x554A3420), blurRadius: 6, offset: Offset(0, 3))],
      ),
      child: Stack(
        children: [
          if (photo case final photo?)
            Positioned.fill(child: CustomPaint(painter: _CoverPhoto(photo, part!)))
          else if (cover.photo case final photo?)
            Positioned.fill(
              child: Image.file(
                editor.shelf.stickerFile(photo),
                fit: BoxFit.cover,
                cacheWidth: 700,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox(),
              ),
            ),
          Positioned.fill(
            child: ListenableBuilder(
              listenable: editor,
              builder: (_, _) => CustomPaint(
                painter: _CoverPainter(
                  cover,
                  sticker: switch (cover.sticker) {
                    final id? => editor.picture(id),
                    null => null,
                  },
                  plain: hasPhoto,
                ),
              ),
            ),
          ),
          if (spine > 0)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: spine,
              child: ColoredBox(color: cover.color),
            ),
          Positioned(
            left: spine,
            top: 0,
            bottom: 0,
            width: 6,
            child: const ColoredBox(color: Color(0x29000000)),
          ),
          const Positioned(
            right: 8,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: Color(0x471E0F05)),
          ),
          if (cover.named)
            Positioned(
              left: w * (named ? 0.17 : 0.26),
              top: h * 0.22,
              width: w * (named ? 0.64 : 0.48),
              height: h * (named ? 0.24 : 0.16),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xEBFFFAF0),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: named
                    ? Padding(
                        padding: const EdgeInsets.all(5),
                        child: Center(
                          child: Text(
                            book.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontSize: math.min(16, 13 * scale / 0.92),
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF3C230F),
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

class _CoverPhoto extends CustomPainter {
  const _CoverPhoto(this.photo, this.part);

  final ui.Image photo;
  final Rect part;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    photo,
    part,
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  bool shouldRepaint(_CoverPhoto old) => old.part != part || !identical(old.photo, photo);
}

/// The pattern of a cover, and the sticker on it.
class _CoverPainter extends CustomPainter {
  const _CoverPainter(this.cover, {required this.sticker, required this.plain});

  final Cover cover;
  final ui.Image? sticker;

  /// Without the pattern: there's a photo.
  final bool plain;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final step = size.width / 9;
    final ink = Paint()
      ..isAntiAlias = true
      ..color = cover.color.computeLuminance() > 0.5
          ? const Color(0x33462A0A)
          : const Color(0x47FFFFFF);
    if (!plain) {
      switch (cover.print) {
        case CoverPrint.none:
          break;
        case CoverPrint.dots:
          for (var row = 0; row * step < size.height + step; row++) {
            for (var x = row.isEven ? step / 2 : step; x < size.width + step; x += step) {
              canvas.drawCircle(Offset(x, step / 2 + row * step), step * 0.17, ink);
            }
          }
        case CoverPrint.stripes:
          for (var x = step / 2; x < size.width; x += step) {
            canvas.drawRect(Rect.fromLTWH(x, 0, step * 0.42, size.height), ink);
          }
        case CoverPrint.checks:
          for (var x = step / 2; x < size.width; x += step * 1.4) {
            canvas.drawRect(Rect.fromLTWH(x, 0, step * 0.7, size.height), ink);
          }
          for (var y = step / 2; y < size.height; y += step * 1.4) {
            canvas.drawRect(Rect.fromLTWH(0, y, size.width, step * 0.7), ink);
          }
      }
    }
    final picture = sticker;
    if (picture == null) return;
    void put(Offset middle, double side, double turn) {
      final whole = Size(picture.width.toDouble(), picture.height.toDouble());
      final fitted = whole * (side / whole.longestSide);
      canvas
        ..save()
        ..translate(middle.dx, middle.dy)
        ..rotate(turn)
        ..drawImageRect(
          picture,
          Offset.zero & whole,
          Rect.fromCenter(center: Offset.zero, width: fitted.width, height: fitted.height),
          Paint()..filterQuality = FilterQuality.medium,
        )
        ..restore();
    }

    if (!cover.scattered) {
      // Below the name, or in the middle without one.
      final side = math.min(size.width * 0.56, size.height * (cover.named ? 0.4 : 0.56));
      return put(Offset(size.width * 0.49, size.height * (cover.named ? 0.71 : 0.5)), side, -0.05);
    }
    final apart = size.width / 3.4;
    for (var row = 0; (row - 0.5) * apart < size.height; row++) {
      for (var column = 0; column < 5; column++) {
        put(
          Offset((column + (row.isEven ? 0.4 : -0.1)) * apart, (row + 0.35) * apart),
          apart * 0.56,
          const [-0.25, 0.18, 0.05, -0.1, 0.3][(row * 2 + column) % 5],
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CoverPainter old) =>
      !identical(old.cover, cover) || !identical(old.sticker, sticker) || old.plain != plain;
}
