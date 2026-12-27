import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../routing/router.dart' show Routes;
import '../../ui/packs/motif.dart';
import '../../ui/packs/pack.dart' show PackTape;
import '../collection/presentation/collection_widgets.dart' show pickItemPhoto;
import '../pro/pro_badge.dart';
import '../pro/pro_status.dart';
import 'canvas_words.dart';
import 'cut_page.dart';
import 'editor.dart';
import 'fonts.dart';
import 'page_painter.dart';
import 'paint.dart';
import 'paper_photo.dart';
import 'rolls.dart';
import 'shelf.dart';
import 'skeletons.dart';
import 'things.dart';

part 'canvas_drawers.dart';

const _colors = [
  Color(0xFF2B211B),
  Color(0xFFD9574A),
  Color(0xFFF2937E),
  Color(0xFFF5B63F),
  Color(0xFFFFE5A6),
  Color(0xFF7FA06B),
  Color(0xFF3F7D58),
  Color(0xFF8FC3D0),
  Color(0xFF4F7FA8),
  Color(0xFFA08BE0),
  Color(0xFFF7CFDC),
  Color(0xFF84492A),
  Color(0xFFFFFFFF),
];

const _papers = [
  Color(0xFFFFFDF7),
  Color(0xFFD9B88F),
  Color(0xFFF9E4E0),
  Color(0xFFDFE8D6),
  Color(0xFFDCE9EF),
  Color(0xFF2B292E),
];

const _covers = [
  Color(0xFFC9654F),
  Color(0xFFE3A33B),
  Color(0xFF6F8F5F),
  Color(0xFF4F7FA8),
  Color(0xFF8C6BB1),
  Color(0xFF3A3438),
];

/// A journal, open at a page to decorate: washi pulled off the roll, stickers, pens, words.
class CanvasPage extends ConsumerStatefulWidget {
  const CanvasPage({super.key});

  @override
  ConsumerState<CanvasPage> createState() => _CanvasPageState();
}

class _CanvasPageState extends ConsumerState<CanvasPage> {
  CanvasEditor? _editor;

  @visibleForTesting
  CanvasEditor get editorForTest => _editor!;
  late final AppLifecycleListener _lifecycle;
  final _typing = TextEditingController();
  final _typingFocus = FocusNode();
  bool _writing = false;
  bool _settings = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    _lifecycle = AppLifecycleListener(
      onPause: () => unawaited(_editor?.save()),
      onResume: () {
        if (_editor case final editor?) {
          PagePainter.forget(editor);
          editor.hand.value++;
        }
      },
    );
    if (AppConfig.canvasAsFree) SchedulerBinding.instance.addTimingsCallback(_timed);
  }

  /// The try-out can be built to feel what's free, while PRO isn't on sale yet.
  bool _everything(bool pro) => pro && !AppConfig.canvasAsFree;

  Future<void> _open() async {
    final shelf = await Shelf.open();
    if (!mounted) return;
    final editor = CanvasEditor(shelf, pro: _everything(ref.read(hasEverythingProvider)));
    editor
      ..onRollEmpty = _rollEmpty
      ..onPagesFull = _pagesFull
      ..onWrite = _write;
    await editor.load();
    if (!mounted) return editor.dispose();
    setState(() => _editor = editor);
  }

  /// While it's tried out: how long pictures take, for `adb logcat`.
  final List<FrameTiming> _timings = [];
  void _timed(List<FrameTiming> timings) {
    _timings.addAll(timings);
    for (final one in timings) {
      if (one.totalSpan.inMilliseconds < 60) continue;
      debugPrint(
        'canvas slow: build ${one.buildDuration.inMilliseconds} '
        'raster ${one.rasterDuration.inMilliseconds} ms, painted $lastPainted, '
        'tool ${_editor?.tool.name}',
      );
    }
    if (_timings.length < 120) return;
    String told(Duration Function(FrameTiming one) of) {
      final all = [for (final one in _timings) of(one).inMicroseconds / 1000]..sort();
      return '${all[all.length ~/ 2].toStringAsFixed(1)}/'
          '${all[all.length * 9 ~/ 10].toStringAsFixed(1)}/${all.last.toStringAsFixed(1)}';
    }

    debugPrint(
      'canvas ms (half/90%/most) build ${told((one) => one.buildDuration)} '
      'raster ${told((one) => one.rasterDuration)} things ${_editor?.things.length}',
    );
    _timings.clear();
  }

  @override
  void dispose() {
    if (AppConfig.canvasAsFree) SchedulerBinding.instance.removeTimingsCallback(_timed);
    _lifecycle.dispose();
    unawaited(_editor?.save());
    _editor?.dispose();
    _typing.dispose();
    _typingFocus.dispose();
    super.dispose();
  }

  void _write(Words words, {required bool fresh}) {
    _typing.text = words.text;
    _typing.selection = TextSelection.collapsed(offset: words.text.length);
    setState(() => _writing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_writing) return;
      _typingFocus.requestFocus();
      if (_editor?.single case final words?) _editor!.showBelow(96, words);
    });
  }

  void _written() {
    if (!_writing) return;
    _typingFocus.unfocus();
    setState(() => _writing = false);
    _editor!.endWords();
  }

  Future<void> _rollEmpty(String roll) => _sheet(
    (context) => _RollFinished(
      _editor!,
      roll,
      onPro: () {
        Navigator.pop(context);
        unawaited(this.context.push(Routes.pro));
      },
    ),
  );

  Future<void> _pagesFull() => _needsPro(
    say('20 halaman gratis sudah terpakai', 'All 20 free pages are used'),
    say(
      'Dengan PRO, jurnalmu tanpa batas halaman. Halaman yang sudah ada tetap milikmu.',
      'With PRO your journals have no end. The pages you have stay yours.',
    ),
  );

  Future<void> _needsPro(String title, String text) => _sheet(
    (context) => _ProSheet(
      title: title,
      text: text,
      onPro: () {
        Navigator.pop(context);
        unawaited(this.context.push(Routes.pro));
      },
    ),
  );

  Future<void> _makeWashi([OwnWashi? old]) async {
    final editor = _editor!;
    if (old == null && !editor.pro && editor.shelf.washi.length >= CanvasLimits.freeWashi) {
      return _needsPro(
        say('2 washi buatanmu sudah jadi', 'You made your 2 washi'),
        say(
          'Dengan PRO, kamu bisa membuat washi sebanyak yang kamu mau. '
              'Tahan washi buatanmu untuk mengubahnya.',
          'With PRO you can make as many as you like. Hold one of yours to change it.',
        ),
      );
    }
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => _WashiMaker(editor, old: old)),
    );
    if (id != null && mounted) editor.use(() => editor.roll = id);
  }

  Future<void> _keepLayout() async {
    final editor = _editor!;
    if (!editor.pro) {
      return _needsPro(
        say('Kerangka buatanmu sendiri', 'Layouts of your own'),
        say(
          'Dengan PRO, halaman yang kamu susun bisa disimpan jadi kerangka dan dipakai berkali-kali.',
          'With PRO a page you set out can be saved as a layout, to use again and again.',
        ),
      );
    }
    if (editor.things.isEmpty) {
      editor
        ..use(() => editor.tool = Tool.frames)
        ..use(() => editor.boxing = true)
        ..tell(
          say(
            'Gambar kotaknya dulu di sini, lalu simpan sebagai kerangka.',
            'Draw the boxes here first, then save them as a layout.',
          ),
        );
      return;
    }
    final typed = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(say('Nama kerangka', 'Name of the layout')),
        content: TextField(
          controller: typed,
          autofocus: true,
          maxLength: 20,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (text) => Navigator.pop(context, text),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(say('Batal', 'Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, typed.text),
            child: Text(say('Simpan', 'Save')),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    await editor.keepLayout(name.trim().isEmpty ? say('Kerangkaku', 'My layout') : name.trim());
  }

  void _more() {
    final editor = _editor!;
    unawaited(switch (editor.tool) {
      Tool.washi => _sheet(
        (_) => _allRolls(
          editor,
          onRoll: (id) {
            if (editor.left(id) < 5) {
              unawaited(_rollEmpty(id));
              return;
            }
            editor.use(() {
              _picked(editor.recentRolls, id);
              editor.roll = id;
            });
          },
        ),
      ),
      Tool.stickers => _sheet(
        (context) => _allStickers(
          editor,
          onSticker: (id) {
            Navigator.pop(context);
            _picked(editor.recentStickers, id);
            editor.addSticker(id, _ratioOf(editor, id));
          },
        ),
      ),
      Tool.frames => _sheet(
        (context) => _AllSheet(
          title: say('Semua bentuk', 'All shapes'),
          groups: [
            (
              '',
              [
                for (final form in FrameForm.values)
                  _FormPick(
                    form,
                    color: editor.frameColor,
                    blend: editor.frameBlend,
                    onTap: () {
                      Navigator.pop(context);
                      _picked(editor.recentForms, form);
                      editor
                        ..boxing = false
                        ..shaping = false
                        ..addFrame(form);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
      Tool.words => _sheet((_) {
        final text = _wordsOf(editor)?.text.trim().split('\n').first ?? '';
        return _FontSheet(
          editor,
          sample: text.isEmpty ? say('Minggu pagi, hujan', 'Sunday morning, rain') : text,
        );
      }),
      Tool.hand || Tool.pens => Future<void>.value(),
    });
  }

  Future<ui.Image?> _photo(int width) async {
    final file = await pickItemPhoto(context);
    if (file == null || !mounted) return null;
    final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: width);
    final photo = (await codec.getNextFrame()).image;
    if (mounted) return photo;
    photo.dispose();
    return null;
  }

  Future<void> _fromPhoto() async {
    final photo = await _photo(1100);
    if (photo == null || !mounted) return;
    final cut = await Navigator.push<CutOut>(
      context,
      MaterialPageRoute(builder: (_) => CutPage(photo)),
    );
    if (cut == null || !mounted) return;
    final sticker = await _editor!.shelf.addSticker(cut.png, cut.ratio);
    _editor!.addSticker(sticker.id, sticker.ratio);
  }

  Future<void> _makePaper([PhotoPaper? old]) async {
    final editor = _editor!;
    if (old == null && !editor.pro && editor.shelf.papers.length >= CanvasLimits.freePapers) {
      return _needsPro(
        say('2 kertas dari foto sudah jadi', 'You made your 2 papers'),
        say(
          'Dengan PRO, kamu bisa membuat kertas dari foto sebanyak yang kamu mau. '
              'Tahan kertas buatanmu untuk mengubahnya.',
          'With PRO you can make as many as you like. Hold one of yours to change it.',
        ),
      );
    }
    final photo = old == null ? await _photo(1300) : null;
    if ((old == null && photo == null) || !mounted) return;
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => _PaperMaker(editor, photo: photo, old: old, onPhoto: () => _photo(1300)),
      ),
    );
    if (id != null && mounted) editor.usePaper(editor.paper.withPhoto(id));
  }

  Future<void> _sheet(Widget Function(BuildContext context) build) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
      child: build(context),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final editor = _editor;
    if (editor == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final room = MediaQuery.viewPaddingOf(context);
    ref.listen(hasEverythingProvider, (_, pro) => editor.pro = _everything(pro));
    return PopScope(
      canPop: !_writing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _written();
      },
      child: ListenableBuilder(
        listenable: editor,
        builder: (context, _) => Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: _table(context),
          body: Stack(
            children: [
              Positioned.fill(
                child: _Stage(
                  editor,
                  covered: EdgeInsets.only(
                    top: room.top + _TopBar.height,
                    bottom: room.bottom + _Dock.height,
                  ),
                  onTouch: () {
                    if (_settings) setState(() => _settings = false);
                  },
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _TopBar(
                  editor: editor,
                  onBooks: () => _sheet((_) => _BooksSheet(editor)),
                  onPaper: () =>
                      _sheet((_) => _PaperSheet(editor, onKeep: _keepLayout, onPhoto: _makePaper)),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (editor.zoomed && !editor.busy)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: _Pill(label: say('Paskan', 'Fit'), onTap: editor.fit),
                        ),
                      ),
                    if (editor.chosen.isEmpty)
                      _Hint(editor.message ?? _help(editor))
                    else if (!editor.busy)
                      _Choices(editor),
                    if (_settings) _SettingsCard(editor),
                    _Dock(
                      editor,
                      settings: _settings,
                      onSettings: () => setState(() => _settings = !_settings),
                      onPhoto: _fromPhoto,
                      onRollEmpty: _rollEmpty,
                      onMore: _more,
                      onMake: _makeWashi,
                    ),
                  ],
                ),
              ),
              if (_writing)
                _WriteBar(
                  typing: _typing,
                  focus: _typingFocus,
                  style: editor.wordStyle,
                  onChanged: editor.type,
                  onDone: _written,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- around the page

/// The table the book lies on.
Color _table(BuildContext context) => Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF4A3A28)
    : const Color(0xFFFFD88A);

class _TopBar extends StatelessWidget {
  const _TopBar({required this.editor, required this.onBooks, required this.onPaper});

  static const height = 48.0;

  final CanvasEditor editor;
  final VoidCallback onBooks;
  final VoidCallback onPaper;

  @override
  Widget build(BuildContext context) {
    final last = editor.pageIndex == editor.pageCount - 1;
    Widget button(IconData icon, String label, VoidCallback? onTap) => IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: Icon(icon),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    );
    return ColoredBox(
      color: _table(context).withValues(alpha: 0.94),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              button(
                Icons.arrow_back_rounded,
                MaterialLocalizations.of(context).backButtonTooltip,
                () => Navigator.maybePop(context),
              ),
              button(
                Icons.chevron_left_rounded,
                say('Halaman sebelumnya', 'Page before'),
                editor.pageIndex > 0 ? () => editor.turn(-1) : null,
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _Pill(
                    icon: Icons.menu_book_rounded,
                    label: '${editor.pageIndex + 1}/${editor.pageCount}',
                    spoken: say(
                      'Jurnalku, halaman ${editor.pageIndex + 1} dari ${editor.pageCount}',
                      'My journals, page ${editor.pageIndex + 1} of ${editor.pageCount}',
                    ),
                    onTap: onBooks,
                  ),
                ),
              ),
              button(
                last ? Icons.add_rounded : Icons.chevron_right_rounded,
                last ? say('Tambah halaman', 'Add a page') : say('Halaman berikutnya', 'Next page'),
                () => editor.turn(1),
              ),
              button(
                Icons.dashboard_customize_outlined,
                say('Kertas dan kerangka', 'Paper and layouts'),
                onPaper,
              ),
              button(
                Icons.undo_rounded,
                say('Urungkan', 'Undo'),
                editor.canUndo ? editor.undo : null,
              ),
              button(
                Icons.redo_rounded,
                say('Ulangi', 'Redo'),
                editor.canRedo ? editor.redo : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.onTap,
    this.label,
    this.icon,
    this.on = false,
    this.spoken,
    this.field = false,
    this.face,
  });

  final String? label;
  final IconData? icon;
  final bool on;
  final String? spoken;

  /// On the panel, which is as light as the pill would be.
  final bool field;

  /// The font to show the label in.
  final TextStyle? face;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = on ? colors.onPrimary : colors.onSurface;
    return Semantics(
      button: true,
      selected: on,
      label: spoken ?? label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on
            ? colors.primary
            : field
            ? colors.surfaceContainerHighest
            : colors.surfaceContainerLow,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            padding: EdgeInsets.symmetric(horizontal: label == null ? 11 : 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon case final icon?) Icon(icon, size: 21, color: ink),
                if (icon != null && label != null) const SizedBox(width: 6),
                if (label case final label?)
                  Text(
                    label,
                    maxLines: 1,
                    style: (face ?? const TextStyle(fontWeight: FontWeight.w600)).copyWith(
                      fontSize: face == null ? 15 : 17,
                      color: ink,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Stage extends StatelessWidget {
  const _Stage(this.editor, {required this.covered, required this.onTouch});

  final CanvasEditor editor;
  final EdgeInsets covered;
  final VoidCallback onTouch;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      editor.roomIs(box.biggest, covered);
      return Stack(
        children: [
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) {
                onTouch();
                editor.down(
                  event.pointer,
                  event.localPosition,
                  event.timeStamp,
                  event.kind,
                  event.pressure,
                );
              },
              onPointerMove: (event) =>
                  editor.move(event.pointer, event.localPosition, event.pressure),
              onPointerUp: (event) =>
                  editor.up(event.pointer, event.localPosition, event.timeStamp),
              onPointerCancel: (event) => editor.cancelPointer(event.pointer),
              // Keeps the back gesture of the system and pages behind from taking the finger.
              child: RawGestureDetector(
                gestures: {
                  EagerGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                        EagerGestureRecognizer.new,
                        (_) {},
                      ),
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (editor.ready)
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: PagePainter(editor, MediaQuery.devicePixelRatioOf(context)),
                        ),
                      ),
                    RepaintBoundary(child: CustomPaint(painter: HandPainter(editor))),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

String _much(double left) => switch (left) {
  double.infinity => '∞',
  < 5 => say('Habis', 'Finished'),
  < 995 => '${(left / 10).ceil()} cm',
  _ => '${(left / 1000).toStringAsFixed(1)} m',
};

String _help(CanvasEditor editor) {
  if (editor.selecting) {
    return say('Ketuk beberapa benda, atau tarik kotak.', 'Tap things, or drag a box around them.');
  }
  return switch (editor.tool) {
    Tool.hand => say(
      'Geser untuk melihat, ketuk benda untuk mengubah.',
      'Drag to look, tap a thing to change it.',
    ),
    Tool.washi => () {
      final left = editor.left(editor.roll);
      if (left == double.infinity) {
        return say('Tarik washi di halaman.', 'Pull washi on the page.');
      }
      return say(
        'Tarik washi di halaman. Sisa ${_much(left)}.',
        'Pull washi on the page. ${_much(left)} left.',
      );
    }(),
    Tool.stickers => say('Ketuk stiker untuk menempelnya.', 'Tap a sticker to stick it on.'),
    Tool.frames =>
      editor.boxing
          ? say('Tarik dari sudut ke sudut.', 'Drag from corner to corner.')
          : editor.shaping
          ? say(
              'Gambar bentuknya. Tahan di akhir untuk merapikan.',
              'Draw the shape. Hold at the end to make it neat.',
            )
          : say('Pilih bentuk.', 'Pick a shape.'),
    Tool.pens =>
      editor.erasing
          ? say('Gosok goresan yang ingin dihapus.', 'Rub over the lines to erase.')
          : say('Tulis atau gambar di mana saja.', 'Write or draw anywhere.'),
    Tool.words => say('Ketuk halaman untuk menulis.', 'Tap the page to write.'),
  };
}

/// A word of help on the page, that goes away by itself.
class _Hint extends StatefulWidget {
  const _Hint(this.text);

  final String text;

  @override
  State<_Hint> createState() => _HintState();
}

class _HintState extends State<_Hint> {
  bool _shown = true;
  Timer? _away;

  void _start() {
    _away?.cancel();
    _shown = true;
    _away = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _shown = false);
    });
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_Hint old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _start();
  }

  @override
  void dispose() {
    _away?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: _shown ? 1 : 0,
      duration: const Duration(milliseconds: 220),
      child: Container(
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: const ShapeDecoration(color: Color(0xE62B211B), shape: StadiumBorder()),
        child: Text(
          widget.text,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.25,
            fontWeight: FontWeight.w500,
            color: Color(0xFFFFF8EB),
          ),
        ),
      ),
    ),
  );
}

/// What floats over the page, above the dock.
class _Floating extends StatelessWidget {
  const _Floating({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      elevation: 4,
      shadowColor: const Color(0x884A3420),
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

/// What to do with what's chosen.
class _Choices extends StatelessWidget {
  const _Choices(this.editor);

  final CanvasEditor editor;

  @override
  Widget build(BuildContext context) {
    final all = editor.chosen;
    return _Floating(
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: 6),
                children: [
                  if (all.length > 1)
                    _act(
                      null,
                      editor.isGroup ? say('Pisahkan', 'Part') : say('Gabungkan', 'Group'),
                      editor.groupOrPart,
                    ),
                  _act(Icons.copy_rounded, say('Gandakan', 'Duplicate'), editor.duplicate),
                  _act(Icons.delete_outline_rounded, say('Lepas', 'Take off'), editor.remove),
                  _act(Icons.arrow_upward_rounded, say('Ke depan', 'To the front'), editor.toFront),
                  _act(
                    Icons.arrow_downward_rounded,
                    say('Ke belakang', 'To the back'),
                    editor.toBack,
                  ),
                  _act(
                    editor.allLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                    editor.allLocked ? say('Buka kunci', 'Unlock') : say('Kunci', 'Lock'),
                    editor.lock,
                    on: editor.allLocked,
                  ),
                ],
              ),
            ),
            _act(Icons.check_rounded, say('Selesai', 'Done'), editor.letGo),
          ],
        ),
      ),
    );
  }

  Widget _act(IconData? icon, String label, VoidCallback onTap, {bool on = false}) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: Center(
      child: _Pill(
        icon: icon,
        label: icon == null ? label : null,
        spoken: label,
        on: on,
        field: true,
        onTap: onTap,
      ),
    ),
  );
}

// ---- the drawer of things

/// The tools, and one row of what there is for the one in hand. The rest of its settings are
/// a tap away, so that the page has the screen.
class _Dock extends StatelessWidget {
  const _Dock(
    this.editor, {
    required this.settings,
    required this.onSettings,
    required this.onPhoto,
    required this.onRollEmpty,
    required this.onMore,
    required this.onMake,
  });

  static const height = 144.0;

  final CanvasEditor editor;
  final bool settings;
  final VoidCallback onSettings;
  final VoidCallback onPhoto;
  final ValueChanged<String> onRollEmpty;
  final VoidCallback onMore;
  final void Function([OwnWashi? old]) onMake;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height,
          child: Column(
            children: [
              SizedBox(
                height: 86,
                child: editor.selecting || editor.tool == Tool.hand
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            !editor.selecting
                                ? editor.chosen.isEmpty
                                      ? say(
                                          'Ketuk benda untuk memindah atau mengubahnya, atau pilih alat di bawah.',
                                          'Tap a thing to move or change it, or pick a tool below.',
                                        )
                                      : say(
                                          'Geser bendanya untuk memindah. Ketuk di luar benda kalau sudah.',
                                          'Drag the thing to move it. Tap beside it when done.',
                                        )
                                : say(
                                    'Ketuk beberapa benda, atau tarik kotak mengelilinginya.',
                                    'Tap a few things, or drag a box around them.',
                                  ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                          ),
                        ),
                      )
                    : Row(
                        children: [
                          const SizedBox(width: 10),
                          _Lead(
                            editor,
                            open: settings,
                            onTap: editor.tool == Tool.stickers ? onPhoto : onSettings,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: switch (editor.tool) {
                              Tool.hand => const SizedBox(),
                              Tool.washi => _WashiTray(
                                editor,
                                onRollEmpty: onRollEmpty,
                                onMore: onMore,
                                onMake: onMake,
                              ),
                              Tool.stickers => _StickerTray(editor, onMore: onMore),
                              Tool.frames => _FrameTray(editor, onMore: onMore),
                              Tool.pens => _PenTray(editor),
                              Tool.words => _WordTray(editor, onMore: onMore),
                            },
                          ),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: _Tabs(
                  labels: [
                    (Icons.back_hand_outlined, say('Geser', 'Hand')),
                    (Icons.highlight_alt_rounded, say('Pilih', 'Select')),
                    (Icons.album_outlined, 'Washi'),
                    (Icons.emoji_emotions_outlined, say('Stiker', 'Stickers')),
                    (Icons.category_outlined, say('Bentuk', 'Shapes')),
                    (Icons.edit_outlined, say('Pena', 'Pens')),
                    (Icons.title_rounded, say('Teks', 'Text')),
                  ],
                  selected: switch (editor) {
                    CanvasEditor(selecting: true) => 1,
                    CanvasEditor(tool: Tool.hand) => 0,
                    _ => editor.tool.index + 1,
                  },
                  onSelected: (index) => editor.take(switch (index) {
                    0 => Tool.hand,
                    1 => null,
                    _ => Tool.values[index - 1],
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The start of the row: how the tool in hand is set, and the way to change that. For
/// stickers it's a photo to make one from.
class _Lead extends StatelessWidget {
  const _Lead(this.editor, {required this.open, required this.onTap});

  final CanvasEditor editor;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final photo = editor.tool == Tool.stickers;
    final ink = photo || open ? colors.onPrimary : colors.onSurface;
    Widget dot(Color color, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        // On its own colour it would be gone.
        border: open
            ? Border.all(color: colors.onPrimary, width: 2)
            : Border.all(color: const Color(0x383C230F)),
      ),
    );
    final style = switch (editor.single) {
      final Words words => words.style,
      _ => editor.wordStyle,
    };
    return Semantics(
      button: true,
      label: photo
          ? say('Buat stiker dari foto', 'Make a sticker from a photo')
          : say('Atur', 'Settings'),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: photo || open ? colors.primary : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 56,
            height: 66,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                SizedBox(
                  height: 28,
                  child: Center(
                    child: switch (editor.tool) {
                      Tool.hand => const SizedBox(),
                      Tool.stickers => Icon(Icons.add_a_photo_outlined, color: ink),
                      Tool.washi => Text(
                        '${editor.tapeWidth.round()} mm',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ink),
                      ),
                      Tool.pens => dot(editor.inks[editor.nib]!, switch (editor.nibSize) {
                        < 1 => 14,
                        1 => 20,
                        _ => 27,
                      }),
                      Tool.frames => dot(editor.frameColor, 24),
                      Tool.words => dot(style.color, 24),
                    },
                  ),
                ),
                Text(
                  photo ? say('Foto', 'Photo') : say('Atur', 'Set'),
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Widths, colours and so on of the tool in hand.
class _SettingsCard extends StatelessWidget {
  const _SettingsCard(this.editor);

  final CanvasEditor editor;

  @override
  Widget build(BuildContext context) {
    final rows = editor.selecting
        ? const <Widget>[]
        : switch (editor.tool) {
            Tool.washi => _washiSettings(editor),
            Tool.hand || Tool.stickers => const <Widget>[],
            Tool.frames => _frameSettings(editor),
            Tool.pens => _penSettings(editor),
            Tool.words => [_WordSettings(editor)],
          };
    if (rows.isEmpty) return const SizedBox();
    return _Floating(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: rows),
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.labels, required this.selected, required this.onSelected});

  final List<(IconData, String)> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (final (index, (icon, label)) in labels.indexed)
          Expanded(
            child: Semantics(
              button: true,
              selected: index == selected,
              child: Material(
                color: index == selected ? colors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelected(index),
                  child: SizedBox(
                    height: 52,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 23,
                          color: index == selected ? colors.onPrimary : colors.onSurface,
                        ),
                        FittedBox(
                          child: Text(
                            label,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: index == selected ? colors.onPrimary : colors.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// One thing in the drawer to pick.
class _Pick extends StatelessWidget {
  const _Pick({
    required this.child,
    required this.label,
    required this.onTap,
    this.on = false,
    this.spoken,
    this.ink,
    this.onLongPress,
  });

  final Widget child;
  final String label;
  final String? spoken;
  final Color? ink;
  final VoidCallback? onLongPress;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: spoken == null ? label : '$spoken, $label',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? colors.surfaceContainerHighest : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: on ? BorderSide(color: colors.primary, width: 2.5) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox(
            width: 66,
            height: 74,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(height: 48, width: 56, child: Center(child: child)),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A brown square with what it does: the first in a tray.
class _Make extends StatelessWidget {
  const _Make(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(color: colors.primary, borderRadius: BorderRadius.circular(13)),
      child: Icon(icon, color: colors.onPrimary),
    );
  }
}

Widget _row(List<Widget> children, {double height = 50, double inset = 12}) => SizedBox(
  height: height,
  child: ListView.separated(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(horizontal: inset),
    itemCount: children.length,
    separatorBuilder: (_, _) => const SizedBox(width: 6),
    itemBuilder: (_, index) => Center(child: children[index]),
  ),
);

const _nearlyOut = Color(0xFFB4481E);

class _WashiTray extends StatelessWidget {
  const _WashiTray(
    this.editor, {
    required this.onRollEmpty,
    required this.onMore,
    required this.onMake,
  });

  final CanvasEditor editor;
  final ValueChanged<String> onRollEmpty;
  final VoidCallback onMore;
  final void Function([OwnWashi? old]) onMake;

  @override
  Widget build(BuildContext context) {
    final names = {
      for (final own in editor.shelf.washi) own.id: say('Buatanmu', 'Your own'),
      for (final roll in allRolls) roll.id: roll.name,
    };
    final rolls = _front([...names.keys], editor.recentRolls);
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
      children: [
        _Pick(
          label: say('Buat', 'Make'),
          spoken: say('Washi sendiri', 'Your own washi'),
          onTap: onMake,
          child: const _Make(Icons.add_rounded),
        ),
        for (final id in rolls)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: _RollPick(
              editor,
              id,
              name: names[id]!,
              left: editor.left(id),
              on: id == editor.roll,
              onTap: () =>
                  editor.left(id) < 5 ? onRollEmpty(id) : editor.use(() => editor.roll = id),
              onLongPress: ownWashi[id] == null ? null : () => onMake(ownWashi[id]),
            ),
          ),
        _More(onTap: onMore),
      ],
    );
  }
}

class _RollPick extends StatelessWidget {
  const _RollPick(
    this.editor,
    this.roll, {
    required this.name,
    required this.left,
    required this.onTap,
    this.onLongPress,
    this.on = false,
  });

  final CanvasEditor editor;
  final String roll;
  final String name;
  final double left;
  final bool on;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => _Pick(
    label: _much(left),
    spoken: name,
    on: on,
    ink: left < CanvasLimits.nearlyOut && Theme.of(context).brightness == Brightness.light
        ? _nearlyOut
        : null,
    onTap: onTap,
    onLongPress: onLongPress,
    child: CustomPaint(
      size: const Size(48, 48),
      painter: _RollPainter(
        roll,
        (left / CanvasLimits.freeRoll).clamp(0, 1),
        pictures: editor.picture,
        age: drawnAgain,
      ),
    ),
  );
}

List<Widget> _washiSettings(CanvasEditor editor) => [
  _row([
    for (final width in const [7.0, 15.0, 30.0])
      _Pill(
        label: '${width.round()} mm',
        on: editor.tapeWidth == width,
        field: true,
        onTap: () => editor.use(() => editor.tapeWidth = width),
      ),
    _Pill(
      icon: Icons.gesture_rounded,
      label: say('Ikuti jari', 'Bends'),
      on: editor.bendy,
      field: true,
      onTap: () => editor.use(() => editor.bendy = !editor.bendy),
    ),
  ]),
];

/// A roll of washi standing up, seen a little from above; the less is left, the thinner.
class _RollPainter extends CustomPainter {
  const _RollPainter(this.roll, this.left, {this.pictures, this.age = 0});

  final Pictures? pictures;
  final int age;

  final String roll;
  final double left;

  @override
  void paint(Canvas canvas, Size size) {
    final tape = tapeOf(roll);
    final (rx, ry) = (17 + 6 * left, 9 + 3 * left);
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / 52);
    final side = Path()
      ..moveTo(-rx, -8)
      ..lineTo(-rx, 10)
      ..arcTo(
        Rect.fromCenter(center: const Offset(0, 10), width: rx * 2, height: ry * 2),
        math.pi,
        -math.pi,
        false,
      )
      ..lineTo(rx, -8)
      ..close();
    canvas
      ..save()
      ..clipPath(side)
      ..drawPath(side, Paint()..color = left > 0 ? tape.color : const Color(0xFFC79A6B));
    for (var i = -2; i < 2 && left > 0; i++) {
      canvas
        ..save()
        ..translate(i * 17.0, i == -2 || i == 1 ? 1 : 5)
        ..scale(17 / Motif.size);
      tape.motif.paint(canvas, tape.ink);
      canvas.restore();
    }
    if (ownWashi[roll] case final own? when left > 0 && own.pictures.isNotEmpty) {
      for (var i = 0; i < 3; i++) {
        final picture = pictures?.call(own.pictures[i % own.pictures.length]);
        if (picture == null) continue;
        final (w, h) = (picture.width.toDouble(), picture.height.toDouble());
        final fit = 15 / math.max(w, h);
        canvas.drawImageRect(
          picture,
          Rect.fromLTWH(0, 0, w, h),
          Rect.fromCenter(
            center: Offset((i - 1) * 16, i == 1 ? 11 : 8),
            width: w * fit,
            height: h * fit,
          ),
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
    }
    canvas
      ..drawRect(
        const Rect.fromLTRB(-24, -20, 24, 26),
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0x47281405), Color(0x33FFFFFF), Color(0x52281405)],
            stops: [0, 0.35, 1],
          ).createShader(const Rect.fromLTRB(-24, -20, 24, 26)),
      )
      ..restore();
    void ring(double x, double y, Color color) => canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, -8), width: x * 2, height: y * 2),
      Paint()..color = color,
    );
    ring(rx, ry, left > 0 ? tape.color : const Color(0xFFC79A6B));
    ring(rx, ry, const Color(0x4DFFFFFF));
    ring(16, 8, const Color(0xFFC79A6B));
    ring(13.5, 6.5, const Color(0xFF7A5236));
  }

  @override
  bool shouldRepaint(_RollPainter old) => old.roll != roll || old.left != left || old.age != age;
}

class _StickerTray extends StatelessWidget {
  const _StickerTray(this.editor, {required this.onMore});

  final CanvasEditor editor;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final cut = {for (final one in editor.shelf.stickers.reversed) one.id: one};
    final all = _front([...cut.keys, ...allStickers], editor.recentStickers);
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
      children: [
        for (final id in all)
          SizedBox(
            width: 66,
            child: _StickerPick(
              editor,
              id,
              onTap: () => editor.addSticker(id, _ratioOf(editor, id)),
              onLongPress: cut[id] == null
                  ? null
                  : () async {
                      await editor.shelf.dropSticker(cut[id]!);
                      editor.use(() {});
                    },
            ),
          ),
        _More(onTap: onMore),
      ],
    );
  }
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({required this.chosen, required this.onColor, this.colors = _colors});

  final Color? chosen;
  final List<Color> colors;
  final ValueChanged<Color> onColor;

  @override
  Widget build(BuildContext context) => _row([
    for (final (index, color) in colors.indexed)
      Semantics(
        button: true,
        selected: color == chosen,
        label: say('Warna ${index + 1}', 'Colour ${index + 1}'),
        child: GestureDetector(
          onTap: () => onColor(color),
          child: Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: color == chosen
                  ? Border.all(color: Theme.of(context).colorScheme.primary, width: 3)
                  : null,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0x383C230F)),
              ),
            ),
          ),
        ),
      ),
  ]);
}

class _FrameTray extends StatelessWidget {
  const _FrameTray(this.editor, {required this.onMore});

  final CanvasEditor editor;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => ListView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
    children: [
      _Pick(
        label: say('Kotak garis', 'Outline'),
        on: editor.boxing,
        onTap: () => editor.use(
          () => editor
            ..boxing = !editor.boxing
            ..shaping = false,
        ),
        child: const _Make(Icons.crop_din_rounded),
      ),
      _Pick(
        label: say('Gambar', 'Draw'),
        spoken: say('Bentuk buatan tangan', 'A shape by hand'),
        on: editor.shaping,
        onTap: () => editor.use(
          () => editor
            ..shaping = !editor.shaping
            ..boxing = false,
        ),
        child: const _Make(Icons.gesture_rounded),
      ),
      for (final form in _front(FrameForm.values, editor.recentForms))
        _FormPick(
          form,
          color: editor.frameColor,
          blend: editor.frameBlend,
          onTap: () => editor
            ..boxing = false
            ..shaping = false
            ..addFrame(form),
        ),
      _More(onTap: onMore),
    ],
  );
}

List<Widget> _frameSettings(CanvasEditor editor) => [
  Row(
    children: [
      if (editor.chosenThings.any((thing) => thing is Frame))
        Padding(
          padding: const EdgeInsets.only(left: 14),
          child: _Pill(label: say('Isi/garis', 'Fill/line'), field: true, onTap: editor.hollow),
        ),
      Expanded(
        child: _ColorRow(chosen: editor.frameColor, onColor: editor.colour),
      ),
    ],
  ),
  _row([
    for (final (lean, icon, label) in [
      (null, Icons.square_rounded, say('Satu warna', 'One colour')),
      (Lean.down, Icons.south_rounded, say('Gradasi ke bawah', 'Blend downwards')),
      (Lean.across, Icons.east_rounded, say('Gradasi ke samping', 'Blend sideways')),
      (Lean.slant, Icons.south_east_rounded, say('Gradasi miring', 'Blend aslant')),
      (
        Lean.round,
        Icons.blur_circular_rounded,
        say('Gradasi dari tengah', 'Blend from the middle'),
      ),
    ])
      _Pill(
        icon: icon,
        spoken: label,
        on: _blendOf(editor)?.lean == lean,
        field: true,
        onTap: () => editor.blendTo(
          lean == null ? null : (to: _blendOf(editor)?.to ?? const Color(0xFFFFE5A6), lean: lean),
        ),
      ),
  ]),
  if (_blendOf(editor) case final blend?)
    _ColorRow(chosen: blend.to, onColor: (color) => editor.blendTo((to: color, lean: blend.lean))),
];

/// Of the shape that's chosen, or else of the next one.
Blend? _blendOf(CanvasEditor editor) => switch (editor.single) {
  Frame(:final blend) => blend,
  _ => editor.frameBlend,
};

class _FormPainter extends CustomPainter {
  const _FormPainter(this.form, this.color, this.blend);

  final FrameForm form;
  final Color color;
  final Blend? blend;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    frameOutline(form, Offset.zero & size, 4),
    fillOf(color, blend, Offset.zero & size),
  );

  @override
  bool shouldRepaint(_FormPainter old) =>
      old.color != color || old.form != form || old.blend != blend;
}

/// A pen by the line it draws.
class _PenPick extends StatelessWidget {
  const _PenPick({required this.label, required this.on, required this.onTap, required this.child});

  final String label;
  final bool on;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: on ? BorderSide(color: colors.primary, width: 2.5) : BorderSide.none,
    );
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: colors.surfaceContainerHighest,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 76),
            height: 66,
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                child,
                Text(
                  label,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.nib, this.color);

  final Nib nib;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Wide ones are drawn smaller, or the wave in them can't be seen.
    final scale = switch (nib) {
      Nib.paint => 1.1,
      Nib.marker || Nib.soft => 2.0,
      _ => 3.0,
    };
    canvas.scale(scale);
    final (w, h) = (size.width / scale, size.height / scale);
    paintStroke(
      canvas,
      Stroke(
        nib: nib,
        color: color,
        // The tips of a brush are long.
        size: nib == Nib.brush ? 0.55 : 1,
        points: [
          for (var i = 0; i <= 24; i++)
            Offset(w * (0.1 + 0.8 * i / 24), h * (0.5 - 0.2 * math.sin(i / 24 * math.pi * 2))),
        ],
      ),
    );
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.nib != nib || old.color != color;
}

class _PenTray extends StatelessWidget {
  const _PenTray(this.editor);

  final CanvasEditor editor;

  @override
  Widget build(BuildContext context) => _row(height: 86, inset: 6, [
    for (final (nib, label) in [
      (Nib.pencil, say('Pensil', 'Pencil')),
      (Nib.pen, say('Pulpen', 'Pen')),
      (Nib.fountain, say('Kaligrafi', 'Fountain')),
      (Nib.brush, say('Kuas', 'Brush')),
      (Nib.paint, say('Cat', 'Paint')),
      (Nib.marker, say('Stabilo', 'Marker')),
      (Nib.crayon, say('Krayon', 'Crayon')),
      (Nib.dashes, say('Putus-putus', 'Dashes')),
      (Nib.neon, 'Neon'),
      (Nib.soft, say('Kabur', 'Soft')),
      (Nib.glossy, say('3D', '3D')),
    ])
      _PenPick(
        label: label,
        on: !editor.erasing && editor.nib == nib,
        onTap: () => editor.use(
          () => editor
            ..nib = nib
            ..selecting = false
            ..erasing = false,
        ),
        child: CustomPaint(size: const Size(60, 34), painter: _LinePainter(nib, editor.inks[nib]!)),
      ),
    _PenPick(
      label: say('Hapus', 'Erase'),
      on: editor.erasing,
      onTap: () => editor.use(
        () => editor
          ..erasing = true
          ..selecting = false,
      ),
      child: const SizedBox(height: 34, child: Icon(Icons.auto_fix_normal_rounded, size: 26)),
    ),
  ]);
}

List<Widget> _penSettings(CanvasEditor editor) => [
  _row([
    for (final (size, dot, label) in [
      (0.6, 6.0, say('Tipis', 'Thin')),
      (1.0, 11.0, say('Sedang', 'Medium')),
      (1.8, 18.0, say('Tebal', 'Thick')),
    ])
      _Pill(
        icon: null,
        label: null,
        spoken: label,
        on: editor.nibSize == size,
        field: true,
        onTap: () => editor.use(() => editor.nibSize = size),
      ).withDot(dot, on: editor.nibSize == size),
  ]),
  _ColorRow(
    chosen: editor.inks[editor.nib]!,
    onColor: (color) => editor.use(() {
      editor
        ..inks[editor.nib] = color
        ..erasing = false;
    }),
  ),
];

extension on Widget {
  Widget withDot(double size, {required bool on}) => Builder(
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(width: 60, child: this),
          IgnorePointer(
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? colors.onPrimary : colors.onSurface,
              ),
            ),
          ),
        ],
      );
    },
  );
}

Words? _wordsOf(CanvasEditor editor) => switch (editor.single) {
  final Words words => words,
  _ => null,
};

class _WordTray extends StatelessWidget {
  const _WordTray(this.editor, {required this.onMore});

  final CanvasEditor editor;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final words = _wordsOf(editor);
    final style = words?.style ?? editor.wordStyle;
    return _row(inset: 8, height: 86, [
      _Pill(
        icon: Icons.edit_rounded,
        label: words == null ? say('Tulis', 'Write') : say('Ubah', 'Edit'),
        on: true,
        onTap: () => words == null ? editor.beginWords(null) : editor.editWords(words),
      ),
      _Pill(
        icon: Icons.font_download_outlined,
        label: say('Pilih font', 'All fonts'),
        field: true,
        onTap: onMore,
      ),
      for (final font in {...editor.recentFonts.take(5), style.font, ...ownFonts})
        _Pill(
          label: fontLabel(font),
          on: style.font == font,
          field: true,
          face: fontIsHere(font) ? fontStyle(font, bold: true) : null,
          onTap: () => unawaited(editor.useFont(font)),
        ),
    ]);
  }
}

class _WriteBar extends StatelessWidget {
  const _WriteBar({
    required this.typing,
    required this.focus,
    required this.style,
    required this.onChanged,
    required this.onDone,
  });

  final TextEditingController typing;
  final FocusNode focus;
  final WordStyle style;
  final ValueChanged<String> onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: 0,
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      elevation: 6,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 10,
            children: [
              Expanded(
                child: TextField(
                  controller: typing,
                  focusNode: focus,
                  minLines: 2,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  keyboardType: TextInputType.multiline,
                  decoration: InputDecoration(hintText: say('Tulis di sini', 'Write here')),
                  onChanged: onChanged,
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: onDone,
                child: Text(say('Selesai', 'Done')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ---- sheets

TextStyle? _heading(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800);

/// A roll is finished: on with another one, or PRO.
class _RollFinished extends StatelessWidget {
  const _RollFinished(this.editor, this.roll, {required this.onPro});

  final CanvasEditor editor;
  final String roll;
  final VoidCallback onPro;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final others = [
      for (final one in allRolls)
        if (editor.left(one.id) >= 5) one,
    ].take(12);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        SizedBox(height: 128, child: CustomPaint(painter: _LastScrapPainter(tapeOf(roll)))),
        Text(
          say('Yah, washi ini habis!', 'Aw, this washi is finished!'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Caveat',
            package: 'snailog_core',
            fontSize: 34,
            height: 1.1,
            fontWeight: FontWeight.w700,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 6, 28, 16),
          child: Text(
            say(
              '2 m sudah kamu pakai. Yang tertempel tetap di jurnalmu.',
              'You used all 2 m. What you stuck on stays in your journal.',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, height: 1.35),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(
            say('Lanjut dengan yang lain', 'Go on with another'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        _row(height: 82, [
          for (final one in others)
            _RollPick(
              editor,
              one.id,
              name: one.name,
              left: editor.left(one.id),
              onTap: () {
                editor.use(() {
                  _picked(editor.recentRolls, one.id);
                  editor.roll = one.id;
                });
                Navigator.pop(context);
              },
            ),
        ]),
        Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            spacing: 12,
            children: [
              Text(
                say(
                  'Dengan PRO, semua washi tidak pernah habis.',
                  'With PRO, no washi ever runs out.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w700),
              ),
              FilledButton(
                onPressed: onPro,
                child: Text(say('Lihat snailog PRO', 'See snailog PRO')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The bare core that rolled away, with the last scrap of its washi.
class _LastScrapPainter extends CustomPainter {
  const _LastScrapPainter(this.look);

  final PackTape look;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final scrap = Path()
      ..moveTo(-74, -11)
      ..lineTo(58, -11);
    for (final (x, y) in [(62, -7), (57, -3), (62, 2), (57, 6), (61, 11)]) {
      scrap.lineTo(x.toDouble(), y.toDouble());
    }
    scrap
      ..lineTo(-74, 11)
      ..lineTo(-70, 6)
      ..lineTo(-75, 1)
      ..lineTo(-70, -5)
      ..close();
    canvas
      ..save()
      ..translate(middle.dx + 6, middle.dy + 36)
      ..rotate(-0.06)
      ..drawPath(
        scrap.shift(const Offset(0, 2)),
        Paint()
          ..color = const Color(0x404A2D0A)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      )
      ..clipPath(scrap)
      ..drawPaint(Paint()..color = look.color);
    for (var i = 0; i < 6; i++) {
      canvas
        ..save()
        ..translate(-72.0 + i * 24, -9)
        ..scale(18 / Motif.size);
      look.motif.paint(canvas, look.ink);
      canvas.restore();
    }
    canvas
      ..restore()
      ..save()
      ..translate(middle.dx - 40, middle.dy - 62)
      ..rotate(0.16);
    const _RollPainter('', 0).paint(canvas, const Size.square(96));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LastScrapPainter old) => old.look != look;
}

/// The paper of this page, and pages laid out ahead.
class _PaperSheet extends StatefulWidget {
  const _PaperSheet(this.editor, {required this.onKeep, required this.onPhoto});

  final CanvasEditor editor;
  final VoidCallback onKeep;
  final void Function([PhotoPaper? old]) onPhoto;

  @override
  State<_PaperSheet> createState() => _PaperSheetState();
}

class _PaperSheetState extends State<_PaperSheet> {
  int _count = 1;
  final Map<String, List<Thing>> _things = {};

  /// How a layout looks on the paper that's chosen now.
  Leaf _leaf(String id, List<Thing> Function() build) =>
      Leaf(paper: widget.editor.paper, things: _things[id] ??= build());

  Future<void> _drop(Layout layout) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(say('Hapus “${layout.name}”?', 'Delete “${layout.name}”?')),
        content: Text(
          say('Halaman yang sudah memakainya tetap ada.', 'Pages made with it stay as they are.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(say('Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(say('Hapus', 'Delete')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await widget.editor.shelf.dropLayout(layout);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    return ListenableBuilder(
      listenable: editor,
      builder: (context, _) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(say('Kertas', 'Paper'), style: _heading(context)),
          ),
          _ColorRow(
            colors: _papers,
            chosen: editor.paper.photo == null ? editor.paper.color : null,
            onColor: (color) => editor.usePaper(editor.paper.withColor(color)),
          ),
          _row([
            for (final (ruling, label) in [
              (Ruling.none, say('Polos', 'Plain')),
              (Ruling.dots, say('Titik', 'Dots')),
              (Ruling.lines, say('Garis', 'Lines')),
              (Ruling.grid, say('Kotak', 'Grid')),
            ])
              _Pill(
                label: label,
                on: editor.paper.ruling == ruling,
                field: true,
                onTap: () => editor.usePaper(editor.paper.withRuling(ruling)),
              ),
          ]),
          SizedBox(
            height: 128,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _Small(
                  label: say('Dari foto', 'From a photo'),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onPhoto();
                  },
                  child: const SizedBox(
                    height: 72,
                    width: 60,
                    child: Center(child: _Make(Icons.add_a_photo_outlined)),
                  ),
                ),
                for (final (index, paper) in editor.shelf.papers.indexed)
                  _Small(
                    label: say('Foto ${index + 1}', 'Photo ${index + 1}'),
                    on: editor.paper.photo == paper.id,
                    onTap: () => editor.usePaper(editor.paper.withPhoto(paper.id)),
                    onLongPress: () {
                      Navigator.pop(context);
                      widget.onPhoto(paper);
                    },
                    child: LeafThumb(
                      leaf: Leaf(
                        paper: Paper(ruling: Ruling.none, photo: paper.id),
                      ),
                      size: editor.book,
                      pictures: editor.picture,
                      height: 72,
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
            child: Text(say('Kerangka', 'Laid out ahead'), style: _heading(context)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              say(
                'Siapkan kotaknya sekarang, isi kapan saja. “Buat sendiri” menyimpan halaman yang sedang terbuka.',
                'Set out the boxes now, fill them any time. “Your own” saves the page that’s open.',
              ),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
            child: Text(
              say('Pasang di berapa halaman?', 'On how many pages?'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          _row([
            for (final count in const [1, 4, 7])
              _Pill(
                label: say('$count halaman', count == 1 ? '1 page' : '$count pages'),
                on: _count == count,
                field: true,
                onTap: () => setState(() => _count = count),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
            child: Text(switch (_count) {
              4 => say(
                '4 halaman berurutan dengan kerangka yang sama, misalnya untuk 4 minggu.',
                '4 pages in a row with the same layout, for 4 weeks say.',
              ),
              7 => say(
                '7 halaman berurutan dengan kerangka yang sama, misalnya untuk 7 hari.',
                '7 pages in a row with the same layout, for 7 days say.',
              ),
              _ => say('Satu halaman saja.', 'Just one page.'),
            }, style: Theme.of(context).textTheme.bodyLarge),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 170,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _Small(
                  label: say('Buat sendiri', 'Your own'),
                  onTap: () {
                    Navigator.pop(context);
                    widget.onKeep();
                  },
                  child: SizedBox(
                    height: 112,
                    width: 82,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 8,
                      children: [
                        const _Make(Icons.bookmark_add_outlined),
                        if (!editor.pro) const ProBadge(),
                      ],
                    ),
                  ),
                ),
                for (final layout in editor.shelf.layouts)
                  _Small(
                    label: layout.name,
                    onTap: () {
                      Navigator.pop(context);
                      unawaited(editor.layOutOwn(layout, count: _count));
                    },
                    onLongPress: () => _drop(layout),
                    child: LeafThumb(
                      leaf: _leaf(layout.id, () => layout.on(editor.book.page)),
                      size: editor.book,
                      pictures: editor.picture,
                    ),
                  ),
                for (final skeleton in Skeleton.values)
                  _Small(
                    label: skeleton.label,
                    onTap: () {
                      Navigator.pop(context);
                      unawaited(editor.layOut(skeleton, count: _count));
                    },
                    child: LeafThumb(
                      leaf: _leaf(
                        '${skeleton.name} ${editor.paper.isDark}',
                        () => skeleton.build(editor.book.page, editor.lines),
                      ),
                      size: editor.book,
                      pictures: editor.picture,
                    ),
                  ),
              ],
            ),
          ),
          if (AppConfig.canvasAsFree) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 2),
              child: Text(say('Mode percobaan', 'Trying out as'), style: _heading(context)),
            ),
            _row([
              for (final (pro, label) in [(false, say('Gratis', 'Free')), (true, 'PRO')])
                _Pill(
                  label: label,
                  on: editor.pro == pro,
                  field: true,
                  onTap: () => editor.use(() => editor.pro = pro),
                ),
            ]),
          ],
        ],
      ),
    );
  }
}

class _Small extends StatelessWidget {
  const _Small({
    required this.label,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.on = false,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: on ? colors.surfaceContainerHighest : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: on ? BorderSide(color: colors.primary, width: 2.5) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              child,
              const SizedBox(height: 8),
              Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The books on the shelf, and the pages of the open one.
class _BooksSheet extends StatefulWidget {
  const _BooksSheet(this.editor);

  final CanvasEditor editor;

  @override
  State<_BooksSheet> createState() => _BooksSheetState();
}

class _BooksSheetState extends State<_BooksSheet> {
  final Map<String, Leaf> _leaves = {};
  final _name = TextEditingController();
  bool _making = false;
  BookSize _size = BookSize.a5;
  Color _cover = _covers[1];

  CanvasEditor get _editor => widget.editor;
  Shelf get _shelf => widget.editor.shelf;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    await _editor.save();
    for (final page in [..._shelf.current.pages]) {
      if (_leaves.containsKey(page) && page != _shelf.page) continue;
      final leaf = await _shelf.read(page);
      if (!mounted) return;
      setState(() => _leaves[page] = leaf);
    }
  }

  Future<void> _make() async {
    if (!_editor.room(1)) {
      Navigator.pop(context);
      _editor.onPagesFull?.call();
      return;
    }
    final name = _name.text.trim();
    await _editor.save();
    await _shelf.addBook(
      Book(
        id: freshId(),
        name: name.isEmpty ? say('Jurnal baru', 'New journal') : name,
        size: _size,
        color: _cover,
        pages: [freshId()],
      ),
    );
    await _editor.load();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _tear(String page, int number) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(say('Sobek halaman $number?', 'Tear out page $number?')),
        content: Text(
          say('Isinya ikut hilang dan tidak bisa dikembalikan.', "What's on it is gone for good."),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(say('Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(say('Sobek', 'Tear out')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _editor.save();
    final open = page == _shelf.page;
    await _shelf.tear(page);
    _leaves.remove(page);
    if (open) await _editor.load();
    if (mounted) unawaited(_read());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final book = _shelf.current;
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 166,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final one in _shelf.books)
                  _Small(
                    label: one.name,
                    on: one == book,
                    onTap: () async {
                      if (one == book) return;
                      await _editor.open(one.id, one.pages.first);
                      setState(() {});
                      unawaited(_read());
                    },
                    child: _Cover(one),
                  ),
                _Small(
                  label: say('Buku baru', 'New book'),
                  onTap: () => setState(() => _making = !_making),
                  child: const SizedBox(
                    height: 100,
                    width: 70,
                    child: Center(child: _Make(Icons.add_rounded)),
                  ),
                ),
              ],
            ),
          ),
          if (_making)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                spacing: 8,
                children: [
                  TextField(
                    controller: _name,
                    maxLength: 24,
                    decoration: InputDecoration(
                      labelText: say('Nama buku', 'Name of the book'),
                      counterText: '',
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final size in BookSize.values)
                        _Pill(
                          label: size.label,
                          on: size == _size,
                          field: true,
                          onTap: () => setState(() => _size = size),
                        ),
                    ],
                  ),
                  _ColorRow(
                    colors: _covers,
                    chosen: _cover,
                    onColor: (color) => setState(() => _cover = color),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _make,
                      child: Text(say('Buat buku', 'Make the book')),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(book.name, style: _heading(context)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
            child: Text(
              [
                _editor.pro
                    ? say('${book.pages.length} halaman.', 'Pages: ${book.pages.length}.')
                    : say(
                        '${_shelf.pageCount} dari ${CanvasLimits.freePages} halaman terpakai.',
                        '${_shelf.pageCount} of ${CanvasLimits.freePages} pages used.',
                      ),
                say('Tahan sebuah halaman untuk menyobeknya.', 'Hold a page to tear it out.'),
              ].join(' '),
              style: theme.textTheme.bodyLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Wrap(
              children: [
                for (final (index, page) in book.pages.indexed)
                  _Small(
                    label: '${index + 1}',
                    on: page == _shelf.page,
                    onTap: () {
                      Navigator.pop(context);
                      if (page != _shelf.page) unawaited(_editor.open(book.id, page));
                    },
                    onLongPress: () => _tear(page, index + 1),
                    child: LeafThumb(
                      leaf: _leaves[page] ?? const Leaf(),
                      size: book.size,
                      pictures: _editor.picture,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover(this.book);

  final Book book;

  @override
  Widget build(BuildContext context) {
    final (w, h) = (book.size.width * 0.44, book.size.height * 0.44);
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: book.color,
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(3),
          right: Radius.circular(7),
        ),
        boxShadow: const [BoxShadow(color: Color(0x554A3420), blurRadius: 6, offset: Offset(0, 3))],
      ),
      child: Stack(
        children: [
          const Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 6,
            child: ColoredBox(color: Color(0x29000000)),
          ),
          const Positioned(
            right: 8,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: Color(0x471E0F05)),
          ),
          Positioned(
            left: w * 0.26,
            top: h * 0.22,
            width: w * 0.48,
            height: h * 0.16,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xEBFFFAF0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
