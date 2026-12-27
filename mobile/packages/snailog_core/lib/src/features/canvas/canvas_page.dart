import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../ui/packs/motif.dart';
import '../collection/presentation/collection_widgets.dart' show pickItemPhoto;
import '../pro/pro_status.dart';
import 'canvas_words.dart';
import 'cut_page.dart';
import 'editor.dart';
import 'page_painter.dart';
import 'paint.dart';
import 'rolls.dart';
import 'shelf.dart';
import 'skeletons.dart';
import 'things.dart';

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
  late final AppLifecycleListener _lifecycle;
  final _typing = TextEditingController();
  final _typingFocus = FocusNode();
  bool _writing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    _lifecycle = AppLifecycleListener(onPause: () => unawaited(_editor?.save()));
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

  @override
  void dispose() {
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

  Future<void> _rollEmpty(String roll) async {
    final editor = _editor!;
    await _ask(
      title: say('Gulungan ini sudah habis', 'This roll is finished'),
      text: editor.pro
          ? say('Ambil gulungan baru untuk lanjut.', 'Take a new roll to go on.')
          : say(
              'Satu gulungan berisi 2 m. Dengan PRO, setiap gulungan berisi 10 m.',
              'A roll has 2 m on it. With PRO every roll has 10 m.',
            ),
      picture: CustomPaint(size: const Size(84, 84), painter: _RollPainter(roll, 0)),
      action: say('Ambil gulungan baru', 'Take a new roll'),
      onAction: () => editor.anotherRoll(roll),
    );
  }

  Future<void> _pagesFull() => _ask(
    title: say('20 halaman gratis sudah terpakai', 'All 20 free pages are used'),
    text: say(
      'Dengan PRO, jurnalmu tanpa batas halaman. Halaman yang sudah ada tetap milikmu.',
      'With PRO your journals have no end. The pages you have stay yours.',
    ),
  );

  Future<void> _ask({
    required String title,
    required String text,
    Widget? picture,
    String? action,
    VoidCallback? onAction,
  }) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: picture,
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(action == null ? say('Mengerti', 'All right') : say('Nanti', 'Later')),
        ),
        if (action != null)
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              onAction?.call();
            },
            child: Text(action),
          ),
      ],
    ),
  );

  Future<void> _fromPhoto() async {
    final file = await pickItemPhoto(context);
    if (file == null || !mounted) return;
    final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: 1100);
    final photo = (await codec.getNextFrame()).image;
    if (!mounted) return photo.dispose();
    final cut = await Navigator.push<CutOut>(
      context,
      MaterialPageRoute(builder: (_) => CutPage(photo)),
    );
    if (cut == null || !mounted) return;
    final sticker = await _editor!.shelf.addSticker(cut.png, cut.ratio);
    _editor!.addSticker(sticker.id, sticker.ratio);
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
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF4A3A28)
              : const Color(0xFFFFD88A),
          body: Stack(
            children: [
              SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    _TopBar(
                      editor: editor,
                      onBooks: () => _sheet((_) => _BooksSheet(editor)),
                      onPaper: () => _sheet((_) => _PaperSheet(editor)),
                    ),
                    Expanded(child: _Stage(editor)),
                    _Choices(editor),
                    _Panel(editor, onPhoto: _fromPhoto),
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

class _TopBar extends StatelessWidget {
  const _TopBar({required this.editor, required this.onBooks, required this.onPaper});

  final CanvasEditor editor;
  final VoidCallback onBooks;
  final VoidCallback onPaper;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
    child: Row(
      children: [
        const BackButton(),
        _Pill(label: say('Halaman', 'Page'), onTap: onPaper),
        const SizedBox(width: 6),
        _Pill(
          icon: Icons.menu_book_rounded,
          label: '${editor.pageIndex + 1}/${editor.pageCount}',
          spoken: say(
            'Jurnalku, halaman ${editor.pageIndex + 1} dari ${editor.pageCount}',
            'My journals, page ${editor.pageIndex + 1} of ${editor.pageCount}',
          ),
          onTap: onBooks,
        ),
        const Spacer(),
        IconButton(
          tooltip: say('Urungkan', 'Undo'),
          onPressed: editor.canUndo ? editor.undo : null,
          icon: const Icon(Icons.undo_rounded),
        ),
        IconButton(
          tooltip: say('Ulangi', 'Redo'),
          onPressed: editor.canRedo ? editor.redo : null,
          icon: const Icon(Icons.redo_rounded),
        ),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.onTap,
    this.label,
    this.icon,
    this.on = false,
    this.spoken,
    this.field = false,
  });

  final String? label;
  final IconData? icon;
  final bool on;
  final String? spoken;

  /// On the panel, which is as light as the pill would be.
  final bool field;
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
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ink),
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
  const _Stage(this.editor);

  final CanvasEditor editor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      editor.roomIs(box.biggest);
      return Stack(
        children: [
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) => editor.down(
                event.pointer,
                event.localPosition,
                event.timeStamp,
                event.kind,
                event.pressure,
              ),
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
                      RepaintBoundary(child: CustomPaint(painter: PagePainter(editor))),
                    RepaintBoundary(child: CustomPaint(painter: HandPainter(editor))),
                  ],
                ),
              ),
            ),
          ),
          if (!editor.busy) ...[
            if (editor.pageIndex > 0)
              _Turn(
                left: true,
                icon: Icons.chevron_left_rounded,
                label: say('Halaman sebelumnya', 'Page before'),
                onTap: () => editor.turn(-1),
              ),
            _Turn(
              left: false,
              icon: editor.pageIndex == editor.pageCount - 1
                  ? Icons.add_rounded
                  : Icons.chevron_right_rounded,
              label: editor.pageIndex == editor.pageCount - 1
                  ? say('Tambah halaman', 'Add a page')
                  : say('Halaman berikutnya', 'Next page'),
              onTap: () => editor.turn(1),
            ),
            if (editor.zoomed)
              Positioned(
                right: 12,
                bottom: 8,
                child: _Pill(label: say('Paskan', 'Fit'), onTap: editor.fit),
              ),
          ],
        ],
      );
    },
  );
}

class _Turn extends StatelessWidget {
  const _Turn({required this.left, required this.icon, required this.label, required this.onTap});

  final bool left;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(18);
    return Positioned(
      left: left ? 0 : null,
      right: left ? null : 0,
      top: 0,
      bottom: 0,
      child: Center(
        child: Semantics(
          button: true,
          label: label,
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            elevation: 2,
            shadowColor: const Color(0x884A3420),
            borderRadius: left
                ? const BorderRadius.horizontal(right: round)
                : const BorderRadius.horizontal(left: round),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(width: 30, height: 88, child: Icon(icon, size: 24)),
            ),
          ),
        ),
      ),
    );
  }
}

/// What to do with what's chosen, or else a word of help.
class _Choices extends StatelessWidget {
  const _Choices(this.editor);

  final CanvasEditor editor;

  String get _help {
    if (editor.message case final message?) return message;
    if (editor.selecting) {
      return say(
        'Ketuk beberapa benda, atau tarik kotak.',
        'Tap things, or drag a box around them.',
      );
    }
    return switch (editor.tool) {
      Tool.washi => () {
        final left = editor.left(editor.roll);
        final much = left < 995
            ? '${(left / 10).round()} cm'
            : '${(left / 1000).toStringAsFixed(1)} m';
        return say('Tarik washi di halaman. Sisa $much.', 'Pull washi on the page. $much left.');
      }(),
      Tool.stickers => say('Ketuk stiker untuk menempelnya.', 'Tap a sticker to stick it on.'),
      Tool.frames =>
        editor.boxing
            ? say('Tarik dari sudut ke sudut.', 'Drag from corner to corner.')
            : say('Pilih bentuk.', 'Pick a shape.'),
      Tool.pens =>
        editor.erasing
            ? say('Gosok goresan yang ingin dihapus.', 'Rub over the lines to erase.')
            : say('Tulis atau gambar di mana saja.', 'Write or draw anywhere.'),
      Tool.words => say('Ketuk halaman untuk menulis.', 'Tap the page to write.'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final all = editor.chosen;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            _Pill(
              label: say('Pilih', 'Select'),
              on: editor.selecting,
              onTap: () => editor.use(() => editor.selecting = !editor.selecting),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: all.isEmpty
                  ? Text(
                      _help,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        if (all.length > 1)
                          _act(
                            null,
                            editor.isGroup ? say('Pisahkan', 'Part') : say('Gabungkan', 'Group'),
                            editor.groupOrPart,
                          ),
                        _act(Icons.copy_rounded, say('Gandakan', 'Duplicate'), editor.duplicate),
                        _act(Icons.delete_outline_rounded, say('Lepas', 'Take off'), editor.remove),
                        _act(
                          Icons.arrow_upward_rounded,
                          say('Ke depan', 'To the front'),
                          editor.toFront,
                        ),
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
                        _act(Icons.check_rounded, say('Selesai', 'Done'), () => editor.use(() {})),
                      ],
                    ),
            ),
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
        onTap: onTap,
      ),
    ),
  );
}

// ---- the drawer of things

class _Panel extends StatelessWidget {
  const _Panel(this.editor, {required this.onPhoto});

  final CanvasEditor editor;
  final VoidCallback onPhoto;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: _Tabs(
                labels: [
                  'Washi',
                  say('Stiker', 'Stickers'),
                  say('Bentuk', 'Shapes'),
                  say('Pena', 'Pens'),
                  say('Teks', 'Text'),
                ],
                selected: editor.tool.index,
                onSelected: (index) => editor.use(
                  () => editor
                    ..tool = Tool.values[index]
                    ..selecting = false
                    ..boxing = false,
                ),
              ),
            ),
            SizedBox(
              height: 176,
              child: switch (editor.tool) {
                Tool.washi => _WashiTray(editor),
                Tool.stickers => _StickerTray(editor, onPhoto: onPhoto),
                Tool.frames => _FrameTray(editor),
                Tool.pens => _PenTray(editor),
                Tool.words => _WordTray(editor),
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.labels, required this.selected, required this.onSelected});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surfaceContainerHighest,
        shape: const StadiumBorder(),
      ),
      child: Row(
        children: [
          for (final (index, label) in labels.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: index == selected,
                child: Material(
                  color: index == selected ? colors.primary : Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onSelected(index),
                    child: SizedBox(
                      height: 44,
                      child: Center(
                        child: FittedBox(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: index == selected ? colors.onPrimary : colors.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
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
  });

  final Widget child;
  final String label;
  final String? spoken;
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
          child: SizedBox(
            width: 78,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(height: 56, width: 60, child: Center(child: child)),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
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
      width: 52,
      height: 52,
      decoration: BoxDecoration(color: colors.primary, borderRadius: BorderRadius.circular(16)),
      child: Icon(icon, color: colors.onPrimary),
    );
  }
}

Widget _row(List<Widget> children, {double height = 50}) => SizedBox(
  height: height,
  child: ListView.separated(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    itemCount: children.length,
    separatorBuilder: (_, _) => const SizedBox(width: 6),
    itemBuilder: (_, index) => Center(child: children[index]),
  ),
);

class _WashiTray extends StatelessWidget {
  const _WashiTray(this.editor);

  final CanvasEditor editor;

  @override
  Widget build(BuildContext context) {
    final rolls = allRolls;
    final full = Shelf.rollLength(pro: editor.pro);
    return Column(
      children: [
        SizedBox(
          height: 104,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
            itemCount: rolls.length,
            itemExtent: 82,
            itemBuilder: (context, index) {
              final roll = rolls[index];
              final left = editor.left(roll.id);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _Pick(
                  label: left < 5
                      ? say('Habis', 'Finished')
                      : '${(left / 1000).toStringAsFixed(1)} m',
                  spoken: roll.name,
                  on: roll.id == editor.roll,
                  onTap: () => editor.use(() => editor.roll = roll.id),
                  child: CustomPaint(
                    size: const Size(56, 56),
                    painter: _RollPainter(roll.id, (left / full).clamp(0, 1)),
                  ),
                ),
              );
            },
          ),
        ),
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
      ],
    );
  }
}

/// A roll of washi standing up, seen a little from above; the less is left, the thinner.
class _RollPainter extends CustomPainter {
  const _RollPainter(this.roll, this.left);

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
      ..drawPath(side, Paint()..color = tape.color);
    for (var i = -2; i < 2; i++) {
      canvas
        ..save()
        ..translate(i * 17.0, i == -2 || i == 1 ? 1 : 5)
        ..scale(17 / Motif.size);
      tape.motif.paint(canvas, tape.ink);
      canvas.restore();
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
    ring(rx, ry, tape.color);
    ring(rx, ry, const Color(0x4DFFFFFF));
    ring(16, 8, const Color(0xFFC79A6B));
    ring(13.5, 6.5, const Color(0xFF7A5236));
  }

  @override
  bool shouldRepaint(_RollPainter old) => old.roll != roll || old.left != left;
}

class _StickerTray extends StatelessWidget {
  const _StickerTray(this.editor, {required this.onPhoto});

  final CanvasEditor editor;
  final VoidCallback onPhoto;

  @override
  Widget build(BuildContext context) {
    final cut = editor.shelf.stickers.reversed.toList();
    final own = motifStickers.keys.toList();
    return GridView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisExtent: 74,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
      ),
      itemCount: cut.length + own.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Semantics(
            button: true,
            label: say('Buat stiker dari foto', 'Make a sticker from a photo'),
            child: InkWell(
              onTap: onPhoto,
              borderRadius: BorderRadius.circular(16),
              child: const Center(child: _Make(Icons.add_a_photo_outlined)),
            ),
          );
        }
        final mine = index <= cut.length ? cut[index - 1] : null;
        final id = mine?.id ?? own[index - 1 - cut.length];
        return Semantics(
          button: true,
          label: say('Stiker', 'Sticker'),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => editor.addSticker(id, mine?.ratio ?? 1),
            onLongPress: mine == null
                ? null
                : () async {
                    await editor.shelf.dropSticker(mine);
                    editor.use(() {});
                  },
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: RawImage(image: editor.picture(id), filterQuality: FilterQuality.medium),
            ),
          ),
        );
      },
    );
  }
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({required this.chosen, required this.onColor, this.colors = _colors});

  final Color chosen;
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
  const _FrameTray(this.editor);

  final CanvasEditor editor;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SizedBox(
        height: 104,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
          children: [
            _Pick(
              label: say('Kotak garis', 'Outline'),
              on: editor.boxing,
              onTap: () => editor.use(() => editor.boxing = !editor.boxing),
              child: const _Make(Icons.crop_din_rounded),
            ),
            for (final form in FrameForm.values)
              _Pick(
                label: switch (form) {
                  FrameForm.box => say('Kotak', 'Box'),
                  FrameForm.circle => say('Bulat', 'Circle'),
                  FrameForm.heart => say('Hati', 'Heart'),
                  FrameForm.star => say('Bintang', 'Star'),
                  FrameForm.cloud => say('Awan', 'Cloud'),
                },
                onTap: () {
                  editor
                    ..boxing = false
                    ..addFrame(form);
                },
                child: CustomPaint(
                  size: form == FrameForm.cloud ? const Size(48, 34) : const Size(44, 42),
                  painter: _FormPainter(form, editor.frameColor),
                ),
              ),
          ],
        ),
      ),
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
    ],
  );
}

class _FormPainter extends CustomPainter {
  const _FormPainter(this.form, this.color);

  final FrameForm form;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawPath(frameOutline(form, Offset.zero & size, 4), Paint()..color = color);

  @override
  bool shouldRepaint(_FormPainter old) => old.color != color || old.form != form;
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
                  style: const TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w700),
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
  Widget build(BuildContext context) => Column(
    children: [
      _row(height: 74, [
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
            child: CustomPaint(
              size: const Size(60, 34),
              painter: _LinePainter(nib, editor.inks[nib]!),
            ),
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
      ]),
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
    ],
  );
}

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

class _WordTray extends StatelessWidget {
  const _WordTray(this.editor);

  final CanvasEditor editor;

  @override
  Widget build(BuildContext context) {
    final words = switch (editor.single) {
      final Words words => words,
      _ => null,
    };
    final style = words?.style ?? editor.wordStyle;
    return Column(
      children: [
        const SizedBox(height: 6),
        _row([
          _Pill(
            icon: Icons.edit_rounded,
            label: words == null ? say('Tulis', 'Write') : say('Ubah', 'Edit'),
            on: true,
            onTap: () => words == null ? editor.beginWords(null) : editor.editWords(words),
          ),
          for (final font in wordFonts)
            Semantics(
              button: true,
              selected: style.font == font,
              label: font,
              child: _Pill(
                label: font == 'Caveat'
                    ? say('Tulisan tangan', 'Handwritten')
                    : say('Rapi', 'Neat'),
                on: style.font == font,
                field: true,
                onTap: () => editor.styleWords((style) => style.copyWith(font: font)),
              ),
            ),
        ]),
        _row([
          _Pill(
            icon: Icons.format_bold_rounded,
            spoken: say('Tebal', 'Bold'),
            on: style.bold,
            field: true,
            onTap: () => editor.styleWords((one) => one.copyWith(bold: !style.bold)),
          ),
          for (final (align, icon, label) in [
            (TextAlign.left, Icons.format_align_left_rounded, say('Rata kiri', 'Left')),
            (TextAlign.center, Icons.format_align_center_rounded, say('Rata tengah', 'Centre')),
            (TextAlign.right, Icons.format_align_right_rounded, say('Rata kanan', 'Right')),
          ])
            _Pill(
              icon: icon,
              spoken: label,
              on: style.align == align,
              field: true,
              onTap: () => editor.styleWords((style) => style.copyWith(align: align)),
            ),
          _Pill(
            icon: Icons.text_decrease_rounded,
            spoken: say('Lebih kecil', 'Smaller'),
            field: true,
            onTap: () =>
                editor.styleWords((style) => style.copyWith(size: math.max(3, style.size / 1.15))),
          ),
          _Pill(
            icon: Icons.text_increase_rounded,
            spoken: say('Lebih besar', 'Larger'),
            field: true,
            onTap: () =>
                editor.styleWords((style) => style.copyWith(size: math.min(40, style.size * 1.15))),
          ),
        ]),
        _ColorRow(
          chosen: style.color,
          onColor: (color) => editor.styleWords((style) => style.copyWith(color: color)),
        ),
      ],
    );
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

/// The paper of this page, and pages laid out ahead.
class _PaperSheet extends StatefulWidget {
  const _PaperSheet(this.editor);

  final CanvasEditor editor;

  @override
  State<_PaperSheet> createState() => _PaperSheetState();
}

class _PaperSheetState extends State<_PaperSheet> {
  int _count = 1;
  late final _skeletons = {
    for (final skeleton in Skeleton.values)
      skeleton: skeleton.build(
        widget.editor.book.page,
        widget.editor.paper.isDark ? const Color(0xFFE9DDCB) : const Color(0xFF6B5443),
      ),
  };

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
            chosen: editor.paper.color,
            onColor: (color) => editor.usePaper(editor.paper.copyWith(color: color)),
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
                onTap: () => editor.usePaper(editor.paper.copyWith(ruling: ruling)),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 2),
            child: Text(say('Kerangka', 'Laid out ahead'), style: _heading(context)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              say(
                'Siapkan kotaknya sekarang, isi kapan saja.',
                'Set out the boxes now, fill them any time.',
              ),
              style: Theme.of(context).textTheme.bodyLarge,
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
          const SizedBox(height: 10),
          SizedBox(
            height: 170,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final skeleton in Skeleton.values)
                  _Small(
                    label: skeleton.label,
                    onTap: () {
                      Navigator.pop(context);
                      unawaited(editor.layOut(skeleton, count: _count));
                    },
                    child: LeafThumb(
                      leaf: Leaf(paper: editor.paper, things: _skeletons[skeleton]!),
                      size: editor.book,
                      pictures: editor.picture,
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
