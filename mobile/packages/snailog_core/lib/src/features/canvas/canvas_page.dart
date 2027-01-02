import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart' show BaseOptions, Dio, DioException, Response, ResponseType;
import 'package:flutter/foundation.dart' show SynchronousFuture, Uint8List, listEquals, setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter, HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:snailog_api/api_v1.dart'
    show
        Author,
        JournalClient,
        ItemDetail,
        JournalMadeRetrieveKind,
        KindEnum,
        Made,
        MadeKindEnum,
        ModuleEnum,
        ReportRequest,
        ShowMadeRequest,
        ShownMade,
        TakeRequest,
        VisibilityEnum;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../config/app_config.dart';
import '../../routing/router.dart' show Routes;
import '../../theme/app_theme.dart';
import 'recording_player.dart';
import '../feed/application/feed_providers.dart' show authorProvider, feedItemProvider;
import '../feed/presentation/challenge.dart' show JoinChallenge;
import '../feed/presentation/page_viewer.dart' show MakingControls, PlaysMaking;
import '../../core/network/api_providers.dart';
import '../../core/phone.dart' show Phone, phoneProvider;
import '../../core/storage/preferences.dart';
import '../../theme/palette.dart';
import '../../ui/packs/motif.dart';
import '../../ui/packs/pack.dart' show PackTape;
import '../../ui/quick_tile.dart';
import '../../ui/snail.dart' show Snail;
import '../../ui/washi.dart' show PaperPrint, TapedPaper, WashiPattern, WashiTape;
import '../book/book_maker.dart' show openBookFileProvider, shareBookProvider;
import '../collection/application/collection_providers.dart'
    show Paged, PagedController, itemProvider;
import '../../ui/controls.dart' show FilterTabs;
import '../../ui/brand.dart' show Shell;
import '../../ui/in_parts.dart';
import '../../ui/list_end.dart';
import '../../ui/net_picture.dart';
import '../../ui/say.dart';
import '../../ui/search_box.dart';
import '../../ui/surely.dart';
import '../collection/presentation/collection_widgets.dart'
    show AsyncSection, CouldNotLoad, ItemThumb, QuietMessage, pickItemPhoto, printRatio, runAction;
import '../collection/presentation/item_photos.dart' show PhotoPrints;
import '../collection/presentation/labels.dart' show VisibilityLabels;
import '../collection/presentation/paper_fields.dart' show VisibilityPicker;
import '../home/home_order.dart' show hasDigitalProvider;
import '../kept/errand.dart';
import '../kept/kept_collection.dart' show keptProvider;
import '../live/presentation/live_stage.dart' show StageButton;
import '../live/presentation/live_tab.dart' show duration;
import '../people/guests.dart';
import '../people/people_providers.dart' show guestsProvider;
import '../people/sight.dart';
import '../safety/report_sheet.dart';
import '../share/share_page.dart';
import '../../ui/responsive.dart';
import '../pro/pro_badge.dart';
import '../pro/pro_status.dart';
import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import '../notifications/presentation/writing_reminder.dart';
import 'colour_sheet.dart';
import 'coming_back.dart';
import 'cover.dart';
import 'crop_page.dart';
import '../sound/heard_making.dart';
import '../sound/record_button.dart';
import '../sound/sound_panel.dart';
import '../sound/sound_piece.dart';
import '../sound/sound_recorder.dart';
import '../sound/sounds.dart';
import '../sound/sound_widgets.dart' show clockText;
import '../sound/sounds_page.dart' show SoundsPage;
import 'cut_page.dart';
import 'editor.dart';
import 'film_page.dart' show FilmPage;
import 'finding.dart';
import 'fonts.dart';
import 'hand.dart';
import 'hand_lines.dart';
import 'hand_pad.dart';
import 'hand_reader.dart';
import 'hand_sheet.dart';
import 'page_painter.dart';
import 'page_words.dart';
import 'paint.dart';
import 'paper_photo.dart';
import 'plan_icons.dart';
import 'plan_page.dart';
import 'recall.dart';
import 'recall_art.dart';
import 'plan_rings.dart';
import 'planner.dart';
import 'postage_page.dart';
import 'recording.dart';
import 'rolls.dart';
import 'journal_pdf.dart';
import 'journal_stock.dart';
import 'journal_sync.dart';
import 'own_kind.dart';
import 'scissors_page.dart';
import 'shelf.dart';
import 'showing.dart';
import 'skeletons.dart';
import 'small_pictures.dart';
import 'stamp_page.dart';
import 'tag_spot.dart';
import 'things.dart';
import 'thumbs.dart' show motifPicture;
import 'turned_frame.dart';
import 'used.dart';
import 'used_view.dart';
import '../../core/network/line.dart';

export 'own_kind.dart';

part 'bin_page.dart';
part 'book_page.dart';
part 'canvas_drawers.dart';
part 'find_page.dart';
part 'journal_choice.dart';
part 'journals_page.dart';
part 'makers.dart';
part 'page_groups.dart';
part 'page_moves.dart';
part 'page_sight.dart';
part 'page_tabs.dart';
part 'pdf_page.dart';
part 'planner_days.dart';
part 'planner_gather.dart';
part 'planner_ink.dart';
part 'planner_page.dart';
part 'planner_paper.dart';
part 'planner_penned.dart';
part 'planner_sheets.dart';
part 'planner_start.dart';
part 'planners_page.dart';
part 'planner_writing.dart';
part 'recall_sheet.dart';
part 'recall_page.dart';
part 'recall_chain.dart';
part 'recall_list.dart';
part 'recall_paper.dart';
part 'made_view.dart';
part 'making_page.dart';
part 'face_sheet.dart';
part 'use_layout.dart';
part 'washi_maker.dart';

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

/// What a new book is bound in: the amber of old, or the colour chosen for the app.
Color _coverFor(AppPalette palette) => palette.isHoney ? _covers[1] : palette.shade(0.7, 0.115);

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
  const CanvasPage({this.page, this.cover, super.key});

  /// The one to open; else the one that was open last.
  final String? page;

  /// The id of a book, to decorate its cover instead of a page.
  final String? cover;

  @override
  ConsumerState<CanvasPage> createState() => _CanvasPageState();
}

class _CanvasPageState extends ConsumerState<CanvasPage> with _Makers {
  CanvasEditor? _editor;

  @override
  CanvasEditor get _maker => _editor!;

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
    _recorder; // can't be read any more in dispose
    unawaited(_open());
    _lifecycle = AppLifecycleListener(
      onPause: () => unawaited(_editor?.save()),
      onResume: () {
        if (_editor case final editor?) {
          forgetLooks();
          PagePainter.forget(editor);
          editor.hand.value++;
        }
      },
    );
    if (AppConfig.canvasTimings) SchedulerBinding.instance.addTimingsCallback(_timed);
  }

  /// Why it can't be opened, if it can't.
  Object? _wrong;

  Future<void> _open() async {
    CanvasEditor? editor;
    try {
      final shelf = await Shelf.open();
      if (!mounted) return;
      final page = widget.page;
      if (shelf.books.where((book) => book.pages.contains(page)).firstOrNull case final book?) {
        shelf
          ..book = book.id
          ..page = page!;
      }
      editor =
          CanvasEditor(
              shelf,
              pro: ref.read(hasEverythingProvider),
              cover: shelf.books.where((book) => book.id == widget.cover).firstOrNull,
            )
            ..onRollEmpty = _rollEmpty
            ..onWrite = _write;
      await editor.load();
    } on Object catch (error) {
      debugPrint('journal: can’t be opened: $error');
      editor?.dispose();
      if (mounted) setState(() => _wrong = error);
      return;
    }
    if (!mounted) return editor.dispose();
    openPages.add(editor.seen);
    editor.addListener(_turned);
    setState(() => _editor = editor);
  }

  // ---- its sound

  late final SoundRecorder _recorder = ref.read(soundRecorderProvider.notifier);
  bool get _mixes => _editor?.mixing ?? false;
  bool get _recordsHere => _recorder.of?.kind == SoundKind.page;

  /// What's heard belongs to the page that's open.
  void _turned() {
    final editor = _editor;
    if (editor == null || editor.cover != null || !_recordsHere) return;
    if (_recorder.of?.id == editor.shelf.page) return;
    _recorder.moveTo(aboutPage(editor.shelf.page), title: _pageTitle(editor));
  }

  static String _pageTitle(CanvasEditor editor) =>
      '${editor.shelf.current.name} · ${tr('Page {number}', {'number': editor.pageIndex + 1})}';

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
    if (AppConfig.canvasTimings) SchedulerBinding.instance.removeTimingsCallback(_timed);
    _lifecycle.dispose();
    unawaited(_editor?.save());
    if (_editor case final editor?) {
      openPages.remove(editor.seen);
      editor.removeListener(_turned);
      PagePainter.forget(editor);
      editor.dispose();
    }
    _typing.dispose();
    _typingFocus.dispose();
    if (_recordsHere) scheduleMicrotask(() => unawaited(_recorder.stop()));
    super.dispose();
  }

  void _write(Words words, {required bool fresh}) {
    // Of a long note the page only has how it begins.
    final text = _editor!.saidBy(words);
    _typing.text = text;
    _typing.selection = TextSelection.collapsed(offset: text.length);
    setState(() => _writing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_writing) return;
      _typingFocus.requestFocus();
      if (_editor?.single case final words?) _editor!.showBelow(96, words);
    });
  }

  // ---- a colour that's being mixed

  ({Color start, bool own, ValueChanged<Color> onColor})? _mixer;
  GlobalKey<ColourMixerState> _mixerKey = GlobalKey();

  /// The next touch takes a colour from the page.
  bool _taking = false;

  void _mix(Color start, {required bool own, required ValueChanged<Color> onColor}) {
    _mixerKey = GlobalKey();
    _taking = false;
    _mixer = (start: start, own: own, onColor: onColor);
    _editor!.beginMix();
  }

  void _mixed(Color? color) {
    FocusManager.instance.primaryFocus?.unfocus();
    final (editor, mixer) = (_editor!, _mixer!);
    _taking = false;
    // Also when nothing was moved: it's the one they chose.
    if (color != null) editor.mixed(() => mixer.onColor(color));
    editor.endMix(keep: color != null);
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

  /// The page is on its way out: it's kept right now, for what shows it next.
  void _leave() {
    if (_recordsHere) {
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context, rootNavigator: true);
      unawaited(
        _recorder.stop().then(
          (heard) => SoundPanel.tellKept(messenger, navigator, heard, comes: _recorder.comes),
        ),
      );
    }
    if (_editor case final editor? when editor.ready) {
      final CanvasEditor(:shelf, :book) = editor;
      unawaited(editor.save());
      unawaited(shelf.thumbs.of(editor.cover?.front ?? shelf.page, book));
    }
  }

  /// A new page at the end of the book.
  Future<void> _addPage() async {
    final editor = _editor!..pro = _pro;
    final sight = await _askSight(context);
    if (sight == null || !mounted) return;
    final before = editor.shelf.page;
    await editor.turn(1);
    final page = editor.shelf.page;
    // There can have been no room for a new one: then it's still the one before.
    if (sight.who == VisibilityEnum.private || page == before || !mounted) return;
    await _done(() => editor.shelf.letSee(page, sight.who, people: sight.people));
    if (mounted) setState(() {});
  }

  Future<void> _makeWashi([OwnWashi? old]) async {
    final id = await _newWashi(old);
    if (id != null && mounted) _editor!.pickRoll(id);
  }

  Future<void> _makeStamp() async {
    final id = await _newStamp();
    if (id == null || !mounted) return;
    _picked(_editor!.recentStamps, id);
    _editor!.pickStamp(id);
  }

  Future<void> _fromPhoto() async {
    final sticker = await _newSticker();
    if (sticker != null && mounted) _editor!.addSticker(sticker.id, sticker.ratio);
  }

  Future<void> _postage() async {
    final all = await _newPostage();
    if (all == null || !mounted) return;
    for (final (index, one) in all.indexed) {
      _editor!.addSticker(one.id, one.ratio, beside: index);
    }
  }

  Future<void> _makePaper([PhotoPaper? old]) async {
    final id = await _newPaper(old);
    if (id != null && mounted) _editor!.usePaper(_editor!.paper.withPhoto(id));
  }

  Future<void> _keepLayout() async {
    final editor = _editor!;
    if (!_pro) {
      return _needsPro(
        tr('Layouts of your own'),
        tr('With PRO a page you set out can be saved as a layout, to use again and again.'),
      );
    }
    if (editor.things.isEmpty) {
      editor
        ..use(() => editor.tool = Tool.frames)
        ..use(() => editor.boxing = true)
        ..tell(tr('Draw the boxes here first, then save them as a layout.'));
      return;
    }
    final typed = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Name of the layout')),
        content: TextField(
          controller: typed,
          autofocus: true,
          maxLength: 20,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (text) => Navigator.pop(context, text),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, typed.text),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    await editor.keepLayout(name.trim().isEmpty ? tr('My layout') : name.trim());
  }

  void _more() => unawaited(_allOfTool());

  Future<void> _allOfTool() async {
    final editor = _editor!;
    await switch (editor.tool) {
      Tool.washi => _sheet(
        (_) => _allRolls(
          editor,
          onRoll: (id) {
            if (editor.left(id) < 5 && !(editor.hasTape && editor.rollNow == id)) {
              unawaited(_rollEmpty(id));
              return;
            }
            _picked(editor.recentRolls, id);
            editor.pickRoll(id);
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
        (context) => _AllSheet<FrameForm>(
          title: tr('All shapes'),
          groups: const [('', FrameForm.values)],
          pick: (form) => _FormPick(
            form,
            editor: editor,
            onTap: () {
              Navigator.pop(context);
              _picked(editor.recentForms, form);
              editor
                ..boxing = false
                ..shaping = false
                ..addFrame(form);
            },
          ),
        ),
      ),
      Tool.words => _sheet((_) {
        final text = _wordsOf(editor)?.text.trim().split('\n').first ?? '';
        return _FontSheet(editor, sample: text.isEmpty ? tr('Sunday morning, rain') : text);
      }),
      Tool.pens => _sheet(
        (context) => _allStamps(
          editor,
          onStamp: (id) {
            Navigator.pop(context);
            _picked(editor.recentStamps, id);
            editor.pickStamp(id);
          },
        ),
      ),
      Tool.hand => Future<void>.value(),
    };
  }

  /// A photo as it is, on the page; how it looks is chosen there.
  Future<void> _wholePhoto() async {
    final file = await pickItemPhoto(context);
    if (file == null || !mounted) return;
    final editor = _editor!;
    final id = await _stored(context, () async => editor.shelf.addPhoto(await file.readAsBytes()));
    if (id == null || !mounted) return;
    final photo = await editor.pictureOf(id);
    if (!mounted) return;
    if (photo == null) {
      unawaited(editor.shelf.dropPicture(id));
      return editor.tell(tr('This photo can’t be opened.'));
    }
    editor.addPhoto(id, photo.height / photo.width);
  }

  bool _cropping = false;

  Future<void> _crop(Photo photo) async {
    if (_cropping) return;
    _cropping = true;
    final editor = _editor!;
    // On the page it's smaller, the more there are.
    var picture = await editor.sharp(photo.picture);
    _cropping = false;
    if (!mounted) return picture?.dispose();
    if (picture == null) return editor.tell(tr('This photo can’t be opened.'));
    if (photo.holes.isNotEmpty) {
      final whole = picture;
      picture = withHoles(photo, whole);
      whole.dispose();
    }
    final shown = picture;
    final crop = await Navigator.push<Crop>(
      context,
      MaterialPageRoute(
        builder: (_) => CropPage(shown, part: photo.part, tilt: photo.tilt),
      ),
    );
    shown.dispose();
    if (crop == null || !mounted) return;
    editor.dressPhoto(part: crop.part, tilt: crop.tilt, ratio: crop.ratio);
  }

  /// Around something on the photo: that comes off, and the photo has a hole.
  Future<void> _scissors(Photo photo) async {
    if (_cropping) return;
    _cropping = true;
    final editor = _editor!;
    final picture = await editor.sharp(photo.picture);
    _cropping = false;
    if (!mounted) return picture?.dispose();
    if (picture == null) return editor.tell(tr('This photo can’t be opened.'));
    final cuts = await Navigator.push<List<Cut>>(
      context,
      MaterialPageRoute(
        builder: (_) => ScissorsPage(
          picture,
          photo: photo,
          paper: editor.paper,
          page: editor.book.page,
          pictures: editor.picture,
        ),
      ),
    );
    picture.dispose();
    if (cuts != null && mounted) editor.cutPhoto(photo, cuts);
  }

  /// The stickers that pieces became, by the piece and its edge: once is enough.
  final Map<String, String> _pieceStickers = {};

  Future<void> _toSticker(Photo piece) async {
    if (_cropping) return;
    _cropping = true;
    final editor = _editor!;
    final name = '${piece.id}/${piece.edge.name}';
    if (!editor.shelf.stickers.any((one) => one.id == _pieceStickers[name])) {
      final picture = await editor.sharp(piece.picture);
      if (picture == null || !mounted) {
        _cropping = false;
        picture?.dispose();
        if (mounted) editor.tell(tr('This photo can’t be opened.'));
        return;
      }
      final image = pieceSticker(piece, picture);
      picture.dispose();
      final ratio = image.height / image.width;
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (!mounted) return;
      final sticker = bytes == null
          ? null
          : await _stored(
              context,
              () => editor.shelf.addSticker(bytes.buffer.asUint8List(), ratio),
            );
      _cropping = false;
      if (sticker == null || !mounted) return;
      _pieceStickers[name] = sticker.id;
    }
    _cropping = false;
    unawaited(HapticFeedback.lightImpact());
    editor.tell(tr('It’s with your stickers now'));
  }

  /// What's on the page now, and where.
  Future<void> _used() {
    final editor = _editor!;
    return _showUsed(
      context,
      editor.shelf,
      tr('Page {number}', {'number': editor.pageIndex + 1}),
      usedOn(Leaf(paper: editor.paper, things: editor.things)),
      onFind: (row) {
        Navigator.pop(context);
        editor.find(
          (thing) => usesOf(thing).any((one) => one.kind == row.kind && one.id == row.id),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final editor = _editor;
    if (editor == null) {
      return switch (_wrong) {
        null => const Scaffold(body: Center(child: CircularProgressIndicator())),
        final wrong => Scaffold(
          appBar: AppBar(),
          body: Center(
            child: CouldNotLoad(error: wrong, onRetry: _open),
          ),
        ),
      };
    }
    final room = MediaQuery.viewPaddingOf(context);
    ref.listen(
      hasEverythingProvider,
      (_, pro) => editor.use(() => editor.pro = pro, keepChoice: true),
    );
    return PopScope(
      canPop: !_writing && !_mixes,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return _leave();
        _mixes ? _mixed(null) : _written();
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
                    top: room.top + _TopBar.heightFor(editor),
                    bottom: room.bottom + (editor.mixing ? ColourMixer.height : _Dock.height),
                  ),
                  onTouch: () {
                    // On to something else: the colour is as they left it.
                    if (editor.mixing) _mixerKey.currentState?.keep();
                    if (_settings) setState(() => _settings = false);
                    if (editor.cornering) editor.cornering = false;
                  },
                ),
              ),
              if (editor.mixing && _taking)
                Positioned.fill(
                  child: ColourFromPage(
                    draw: editor.seen,
                    toPage: editor.toPage,
                    wide: editor.book.page.width,
                    onColor: (color) => _mixerKey.currentState?.take(color),
                    onDone: () => setState(() => _taking = false),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _TopBar(
                  editor: editor,
                  recording: ref.watch(soundRecorderProvider.select((now) => now.on)),
                  // What has to be said is said whatever is chosen: that it can't be kept, say.
                  say:
                      (editor.mixing && _taking
                          ? tr('Touch the colour on the page.')
                          : editor.mixing
                          ? ''
                          : null) ??
                      editor.message ??
                      editor.measured ??
                      (editor.cornering ? tr('Tap the corners to make round.') : null) ??
                      (editor.chosen.isEmpty
                          ? _help(editor)
                          : editor.sides.isNotEmpty && !editor.stretched && !_writing
                          ? editor.frameNow == null
                                ? tr('Pull a side: the words move to the next row by themselves.')
                                : tr('Pull a side to make it longer or wider.')
                          : ''),
                  record: TableRecordButton(
                    about: aboutPage(editor.shelf.page),
                    title: _pageTitle(editor),
                  ),
                  onBooks: () => _sheet((_) => _BooksSheet(editor)),
                  onAdd: _addPage,
                  onRecall: () => unawaited(_fromRibbon()),
                  onPaper: () => _sheet(
                    (_) => _PaperSheet(
                      editor,
                      onRecall: () => unawaited(_remindPage()),
                      onKeep: _keepLayout,
                      onPhoto: _makePaper,
                      onMix: _mix,
                      onUsed: () => unawaited(_used()),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                // The code of a colour is typed in the bar: it goes up with the keyboard.
                bottom: editor.mixing ? MediaQuery.viewInsetsOf(context).bottom : 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Dock(
                      editor,
                      mix: _mix,
                      mixer: editor.mixing
                          ? ColourMixer(
                              key: _mixerKey,
                              start: _mixer!.start,
                              own: _mixer!.own,
                              onChanged: (color) => editor.mixed(() => _mixer!.onColor(color)),
                              onDone: _mixed,
                              taking: _taking,
                              onTake: () => setState(() => _taking = !_taking),
                            )
                          : null,
                      writing: _writing,
                      settings: _settings,
                      onSettings: () {
                        setState(() => _settings = !_settings);
                        if (editor.cornering) editor.cornering = false;
                      },
                      onCorners: () {
                        setState(() => _settings = true);
                        editor.cornering = true;
                      },
                      onPhoto: _wholePhoto,
                      onCut: _fromPhoto,
                      onPostage: _postage,
                      onCrop: _crop,
                      onScissors: _scissors,
                      onToSticker: _toSticker,
                      onRollEmpty: _rollEmpty,
                      onMore: _more,
                      onMake: _makeWashi,
                      onStamp: _makeStamp,
                      onRemind: () => unawaited(_remindChosen()),
                      onRecalls: () => unawaited(_readyRecalls()),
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

/// A list of [used], with how each of them looks.
Future<void> _showUsed(
  BuildContext context,
  Shelf shelf,
  String title,
  List<Used> used, {
  ValueChanged<UsedRow>? onFind,
}) => UsedSheet.open(
  context,
  UsedSheet(
    title: title,
    rows: [
      for (final one in used)
        (
          kind: one.kind,
          id: one.id,
          amount: one.amount,
          name: usedName(one.kind, one.id, tags: shelf.tags),
        ),
    ],
    draw: (from, count) async => (await shelf.thumbs.swatches(used.sublist(from, from + count))).$1,
    onFind: onFind,
  ),
);

/// The table the book lies on.
Color _table(BuildContext context) => journalTable(context);

/// What a page lies on, in the colours chosen for the app.
Color journalTable(BuildContext context) =>
    (Theme.of(context).brightness == Brightness.dark ? AppTheme.woodInTheDark : AppTheme.wood).of(
      context,
    );

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.editor,
    required this.say,
    required this.recording,
    required this.record,
    required this.onBooks,
    required this.onAdd,
    required this.onPaper,
    required this.onRecall,
  });

  static const _bar = 48.0;
  static const _strip = 36.0;

  /// A cover has no sound, and no time that's counted.
  static double heightFor(CanvasEditor editor) => editor.cover == null ? _bar + _strip : _bar;

  final CanvasEditor editor;

  /// A word of help. It's here for a moment, in place of what's beside the page anyway: on the
  /// page it would lie over what somebody made.
  final String say;

  /// Then the way to stop stays, whatever there is to say.
  final bool recording;

  /// The sound of this page. Like everything that's always there it's beside the page: what
  /// lies on the page is only what was put there.
  final Widget record;
  final VoidCallback onBooks;

  /// A new page after the last one.
  final VoidCallback onAdd;
  final VoidCallback onPaper;

  /// To the day this page comes back on.
  final VoidCallback onRecall;

  @override
  Widget build(BuildContext context) {
    final page = editor.cover == null;
    final last = page && editor.pageIndex == editor.pageCount - 1;
    final sight = editor.shelf.sightOf(editor.shelf.page);
    Widget button(IconData icon, String label, VoidCallback? onTap) => IconButton(
      tooltip: label,
      onPressed: onTap,
      icon: Icon(icon),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    );
    final back = editor.wayBack;
    final recall = page ? editor.recallNow ?? editor.recallsHere.firstOrNull : null;
    return _ForAMoment(
      say,
      turn: editor.told,
      longer: back != null,
      builder: (context, said, away) => ColoredBox(
        color: _table(context).withValues(alpha: 0.94),
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: _bar,
                child: Row(
                  children: [
                    button(
                      Icons.arrow_back_rounded,
                      MaterialLocalizations.of(context).backButtonTooltip,
                      () => Navigator.maybePop(context),
                    ),
                    if (!page)
                      Expanded(
                        child: said == null
                            ? Text(
                                tr('Cover'),
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                              )
                            : _Told(said, onAway: away, back: back),
                      ),
                    if (page) ...[
                      button(
                        Icons.chevron_left_rounded,
                        tr('Page before'),
                        editor.pageIndex > 0 ? () => editor.turn(-1) : null,
                      ),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _Pill(
                            icon: VisibilityPicker.iconOf(sight),
                            label: '${editor.pageIndex + 1}/${editor.pageCount}',
                            spoken: [
                              tr('My journals, page {page} of {pages}', {
                                'page': editor.pageIndex + 1,
                                'pages': editor.pageCount,
                              }),
                              sight.label,
                            ].join(', '),
                            bare: true,
                            onTap: onBooks,
                          ),
                        ),
                      ),
                      // A planner gets its pages by themselves.
                      if (last && editor.day != null)
                        button(Icons.chevron_right_rounded, tr('Next page'), null)
                      else
                        button(
                          last ? Icons.add_rounded : Icons.chevron_right_rounded,
                          last ? tr('Add a page') : tr('Next page'),
                          last ? onAdd : () => editor.turn(1, more: false),
                        ),
                      button(Icons.dashboard_customize_outlined, tr('Paper and layouts'), onPaper),
                    ],
                    button(Icons.undo_rounded, tr('Undo'), editor.canUndo ? editor.undo : null),
                    button(Icons.redo_rounded, tr('Redo'), editor.canRedo ? editor.redo : null),
                  ],
                ),
              ),
              if (page)
                SizedBox(
                  height: _strip,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: Stack(
                      children: [
                        Visibility.maintain(
                          visible: said == null || recording,
                          child: Row(
                            spacing: 8,
                            children: [
                              Expanded(
                                flex: 2,
                                child: Align(alignment: Alignment.centerLeft, child: record),
                              ),
                              if (said != null && recording)
                                Expanded(
                                  flex: 3,
                                  child: _Told(said, onAway: away, back: back),
                                )
                              else ...[
                                if (editor.zoomed) _fit(context),
                                _Clock(editor),
                                if (recall != null)
                                  _RecallRibbon(recall, short: editor.zoomed, onTap: onRecall),
                              ],
                            ],
                          ),
                        ),
                        if (said != null && !recording)
                          Positioned.fill(
                            child: _Told(said, onAway: away, back: back),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Back to the whole page.
  Widget _fit(BuildContext context) => Semantics(
    button: true,
    child: Material(
      type: MaterialType.transparency,
      shape: StadiumBorder(
        side: BorderSide(color: Theme.of(context).colorScheme.onSurface, width: 1.4),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: editor.fit,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          child: Text(
            tr('Fit'),
            maxLines: 1,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    ),
  );
}

/// How long someone was at this page. It goes on by itself, and stands still, with less ink,
/// when nothing has changed for a while.
class _Clock extends StatefulWidget {
  const _Clock(this.editor);

  final CanvasEditor editor;

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late final Timer _every;
  int _shown = -1;
  bool _ran = false;

  @override
  void initState() {
    super.initState();
    _every = Timer.periodic(const Duration(seconds: 1), (_) {
      final (now, runs) = (widget.editor.spent.inSeconds, widget.editor.counting);
      if (now != _shown || runs != _ran) setState(() {});
    });
  }

  @override
  void dispose() {
    _every.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spent = widget.editor.spent;
    _shown = spent.inSeconds;
    _ran = widget.editor.counting;
    if (_shown == 0 && !_ran) return const SizedBox.shrink();
    String two(int number) => '$number'.padLeft(2, '0');
    final seconds = two(_shown % 60);
    final text = _shown < 3600
        ? '${_shown ~/ 60}:$seconds'
        : '${_shown ~/ 3600}:${two(_shown ~/ 60 % 60)}:$seconds';
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Semantics(
        label: '${tr('Time taken')}: ${duration(spent)}',
        excludeSemantics: true,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 300),
          opacity: _ran ? 0.95 : 0.55,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Icon(
                _ran ? Icons.timer_outlined : Icons.pause_rounded,
                size: 16,
                color: colors.onSurface,
              ),
              Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the clock came to, in words.
class _TimeTaken extends StatelessWidget {
  const _TimeTaken(this.seconds);

  final int seconds;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 6,
    children: [
      const Icon(Icons.timer_outlined, size: 18),
      Flexible(
        child: Text(
          tr('Took {spentTime}', {'spentTime': duration(Duration(seconds: seconds))}),
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
    ],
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
    this.bare = false,
    this.face,
  });

  final String? label;
  final IconData? icon;
  final bool on;
  final String? spoken;

  /// In the bar at the top, where nothing has a ground of its own.
  final bool bare;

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
            : bare
            ? Colors.transparent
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
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (face ?? const TextStyle(fontWeight: FontWeight.w600)).copyWith(
                        fontSize: face == null ? 15 : 17,
                        color: ink,
                      ),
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

  /// How hard a stylus is pressed, 0 to 1. Where it's counted further than that, 1 is an
  /// ordinary touch (iOS): that's in the middle here.
  static double _pressed(PointerEvent event) => event.pressureMax > 1
      ? math.sqrt((event.pressure / event.pressureMax).clamp(0, 1))
      : event.pressure.clamp(0, 1);

  static bool _button(PointerEvent event) =>
      (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus) &&
      event.buttons & (kPrimaryStylusButton | kSecondaryStylusButton) != 0;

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
                  _pressed(event),
                  tilt: event.tilt,
                  button: _button(event),
                );
              },
              onPointerMove: (event) => editor.move(
                event.pointer,
                event.localPosition,
                _pressed(event),
                tilt: event.tilt,
                button: _button(event),
              ),
              onPointerUp: (event) =>
                  editor.up(event.pointer, event.localPosition, event.timeStamp),
              onPointerCancel: (event) => editor.cancelPointer(event.pointer),
              child: MouseRegion(
                cursor: MouseCursor.defer,
                opaque: false,
                onHover: (event) {
                  if (event.kind != PointerDeviceKind.stylus) return;
                  editor.hover(event.localPosition, button: _button(event));
                },
                onExit: (_) => editor.hover(null),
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
                      RepaintBoundary(
                        child: CustomPaint(painter: HandPainter(editor, AppPalette.on(context))),
                      ),
                      RepaintBoundary(
                        child: CustomPaint(painter: TipPainter(editor, AppPalette.on(context))),
                      ),
                    ],
                  ),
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
  < 5 => tr('Used up'),
  < 995 => '${(left / 10).ceil()} cm',
  _ => '${(left / 1000).toStringAsFixed(1)} m',
};

/// What the tool in hand does. For the hand and for choosing it's said below the page already.
String _help(CanvasEditor editor) {
  if (editor.selecting) return '';
  return switch (editor.tool) {
    Tool.hand => '',
    Tool.washi => () {
      final left = editor.left(editor.roll);
      if (left == double.infinity) {
        return tr('Pull washi on the page.');
      }
      return tr('Pull washi on the page. {left} left.', {'left': _much(left)});
    }(),
    Tool.stickers => tr('Tap a sticker to stick it on.'),
    Tool.frames =>
      editor.boxing
          ? tr('Drag from corner to corner.')
          : editor.shaping
          ? tr('Draw the shape. Hold at the end to make it neat.')
          : tr('Pick a shape.'),
    Tool.pens =>
      editor.erasing
          ? tr('Rub over the lines to erase.')
          : switch (editor.nib) {
              Nib.stamp => tr('Press, move it to its place, and let go.'),
              Nib.sponge => tr(
                'Dab here and there, or rub. It gets darker where it’s dabbed again.',
              ),
              _ => tr('Write or draw anywhere. Rest at the end of a line to make it straight.'),
            },
    Tool.words => tr('Tap the page to write.'),
  };
}

/// Something to say, that goes away by itself or when it's tapped.
class _ForAMoment extends StatefulWidget {
  const _ForAMoment(this.text, {required this.builder, this.turn = 0, this.longer = false});

  final String text;

  /// Another one for the same text said once more.
  final int turn;

  /// There's something to tap beside it, so it stays longer.
  final bool longer;

  /// Null once it's been said.
  final Widget Function(BuildContext context, String? said, VoidCallback away) builder;

  @override
  State<_ForAMoment> createState() => _ForAMomentState();
}

class _ForAMomentState extends State<_ForAMoment> {
  bool _shown = true;
  Timer? _timer;

  void _start() {
    _timer?.cancel();
    _shown = widget.text.isNotEmpty;
    if (_shown) _timer = Timer(Duration(milliseconds: widget.longer ? 7000 : 2800), _away);
  }

  void _away() {
    _timer?.cancel();
    if (mounted) setState(() => _shown = false);
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_ForAMoment old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.turn != widget.turn) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _shown ? widget.text : null, _away);
}

/// What's said, in a row that's only so high: a long text gets smaller, so none is cut off.
class _Told extends StatelessWidget {
  const _Told(this.text, {required this.onAway, this.back});

  final String text;
  final VoidCallback onAway;

  /// When it's about something that was just done: how to have it as it was.
  final ({String label, VoidCallback act})? back;

  @override
  Widget build(BuildContext context) => back == null ? _said(context) : _done(context, back!);

  /// Stands out, so a tap by mistake is seen, and put right with one more.
  Widget _done(BuildContext context, ({String label, VoidCallback act}) back) {
    final colors = Theme.of(context).colorScheme;
    // In the dark it's a light one.
    final way = Theme.of(context).brightness == Brightness.dark
        ? colors.surface
        : AppTheme.butter.of(context);
    return Material(
      color: colors.onSurface,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          const SizedBox(width: 14),
          Expanded(
            child: DefaultTextStyle.merge(
              style: TextStyle(color: colors.surface),
              child: _said(context),
            ),
          ),
          InkWell(
            onTap: back.act,
            child: Container(
              constraints: const BoxConstraints(minWidth: 64),
              height: double.infinity,
              alignment: Alignment.center,
              padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
              child: Text(
                back.label,
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: way,
                  decoration: TextDecoration.underline,
                  decorationColor: way,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _said(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onAway,
    child: Semantics(
      liveRegion: true,
      child: LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What to do with what's chosen: in place of the tools, for as long as it's chosen.
class _Choices extends StatelessWidget {
  const _Choices(
    this.editor, {
    required this.onEnds,
    required this.onCorners,
    required this.onRemind,
  });

  final CanvasEditor editor;

  /// How the ends of washi are cut.
  final VoidCallback onEnds;

  /// Which corners of a box are round, and how much.
  final VoidCallback onCorners;

  /// When it brings this page back.
  final VoidCallback onRemind;

  @override
  Widget build(BuildContext context) {
    Widget act(
      IconData icon,
      String label,
      VoidCallback onTap, {
      String? spoken,
      bool on = false,
      bool done = false,
    }) => Expanded(
      child: _Act(icon, label, onTap: onTap, spoken: spoken, on: on, done: done),
    );

    final locked = editor.allLocked;
    final planned = editor.planned.isNotEmpty;
    return Row(
      children: [
        if (editor.chosen.length > 1)
          editor.isGroup
              ? act(
                  Icons.layers_clear_outlined,
                  tr('Split'),
                  editor.groupOrPart,
                  spoken: tr('Ungroup'),
                )
              : act(Icons.layers_outlined, tr('Join'), editor.groupOrPart, spoken: tr('Group')),
        if (!editor.selecting && !locked)
          act(
            Icons.library_add_outlined,
            tr('+ Other'),
            editor.chooseMore,
            spoken: tr('Choose more things, to move or join them'),
          ),
        if (editor.tool == Tool.washi && !editor.selecting)
          act(Icons.content_cut_rounded, tr('Ends'), onEnds, spoken: tr('Cut the ends')),
        if (editor.boxes.isNotEmpty) act(Icons.rounded_corner_rounded, tr('Rounding'), onCorners),
        if (editor.canRecall)
          act(
            Icons.notifications_none_rounded,
            tr('Remind'),
            onRemind,
            spoken: tr('Take me back here'),
            on: editor.recallNow != null,
          ),
        if (planned) ...[
          act(
            Icons.done_all_rounded,
            tr('All alike'),
            () => unawaited(_alike(context, editor)),
            spoken: tr('Make all of them look like this, on every page'),
          ),
          act(
            Icons.settings_backup_restore_rounded,
            tr('Plain'),
            () => unawaited(editor.plainAgain()),
            spoken: tr('Back to the planner style'),
          ),
        ] else
          act(Icons.copy_rounded, tr('Copy'), editor.duplicate, spoken: tr('Duplicate')),
        act(Icons.delete_outline_rounded, tr('Bin'), editor.remove, spoken: tr('Take off')),
        act(Icons.arrow_upward_rounded, tr('Up'), editor.toFront, spoken: tr('To the front')),
        act(Icons.arrow_downward_rounded, tr('Down'), editor.toBack, spoken: tr('To the back')),
        if (!planned || locked)
          act(
            locked ? Icons.lock_rounded : Icons.lock_open_rounded,
            locked ? tr('Locked') : tr('Lock'),
            editor.lock,
            spoken: locked ? tr('Unlock') : tr('Lock'),
            on: locked,
          ),
        act(Icons.check_rounded, tr('Done'), editor.letGo, done: true),
      ],
    );
  }
}

/// A round button with its name below, as high as the row of tools.
class _Act extends StatelessWidget {
  const _Act(
    this.icon,
    this.label, {
    required this.onTap,
    this.spoken,
    this.on = false,
    this.done = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// The whole of it, where the label is short to fit.
  final String? spoken;
  final bool on;

  /// The way out: always at the right, in the colour of what's next.
  final bool done;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (ground, ink) = done
        ? (colors.tertiary, colors.onTertiary)
        : on
        ? (colors.primary, colors.onPrimary)
        : (colors.surfaceContainerHighest, colors.onSurface);
    return Semantics(
      button: true,
      selected: on,
      label: spoken ?? label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 56,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 2,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: ground, shape: BoxShape.circle),
                child: Icon(icon, size: 20, color: ink),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.3,
                      fontWeight: done ? FontWeight.w800 : FontWeight.w500,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- the drawer of things

/// The tools, and one row of what there is for the one in hand. The rest of its settings are
/// a tap away, so that the page has the screen.
class _Dock extends StatelessWidget {
  const _Dock(
    this.editor, {
    required this.mix,
    required this.mixer,
    required this.writing,
    required this.settings,
    required this.onSettings,
    required this.onCorners,
    required this.onPhoto,
    required this.onCut,
    required this.onPostage,
    required this.onCrop,
    required this.onScissors,
    required this.onToSticker,
    required this.onRollEmpty,
    required this.onMore,
    required this.onMake,
    required this.onStamp,
    required this.onRemind,
    required this.onRecalls,
  });

  static const height = 144.0;

  final CanvasEditor editor;
  final MixColour mix;

  /// A colour is being mixed: then that's all there is in it.
  final Widget? mixer;

  /// Words are being typed: that has a button of its own to finish.
  final bool writing;
  final bool settings;
  final VoidCallback onSettings;
  final VoidCallback onCorners;
  final VoidCallback onPhoto;
  final VoidCallback onCut;
  final VoidCallback onPostage;
  final ValueChanged<Photo> onCrop;
  final ValueChanged<Photo> onScissors;
  final ValueChanged<Photo> onToSticker;
  final ValueChanged<String> onRollEmpty;
  final VoidCallback onMore;
  final void Function([OwnWashi? old]) onMake;
  final VoidCallback onStamp;
  final VoidCallback onRemind;

  /// The reminders that are ready to put on the page.
  final VoidCallback onRecalls;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rows = settings && !writing
        ? _settingsOf(editor, onStamps: onMore, onStamp: onStamp, onDone: onSettings)
        : const <Widget>[];
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: mixer == null ? height : ColourMixer.height,
          child: MixesHere(
            mix: mix,
            child: Stack(
              children: [
                ?mixer,
                if (rows.isNotEmpty)
                  Offstage(
                    offstage: mixer != null,
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
                    ),
                  ),
                // Out of sight, not away: a drawer stays where it was pushed to.
                Offstage(
                  key: const ValueKey('drawer'),
                  offstage: rows.isNotEmpty || mixer != null,
                  child: Column(
                    children: [
                      SizedBox(
                        height: 86,
                        child: editor.isOwn && editor.looking && editor.chosen.isEmpty
                            ? _Arranged(editor)
                            : editor.faced.isNotEmpty && !editor.boxed && !editor.allLocked
                            ? _FaceTray(editor)
                            : editor.selecting ||
                                  editor.tool == Tool.hand ||
                                  editor.single is Sticker && editor.recallNow != null
                            ? _Coloured(
                                editor,
                                editor.boxed && !editor.allLocked
                                    ? Padding(
                                        padding: const EdgeInsets.only(top: 5),
                                        child: FittedBox(
                                          child: _Pill(
                                            icon: Icons.emoji_emotions_outlined,
                                            label: tr('Change the icon'),
                                            field: true,
                                            onTap: () => unawaited(_pickHere(context, editor)),
                                          ),
                                        ),
                                      )
                                    : editor.recallNow != null && !editor.allLocked
                                    ? _RecallLine(editor.recallNow!, onTap: onRemind)
                                    : _Explained(
                                        editor.chosen.isNotEmpty && editor.allLocked
                                            ? tr(
                                                'Locked: it stays where it is. Tap Locked to free it.',
                                              )
                                            : editor.chosen.length > 1
                                            ? tr(
                                                '{count} things chosen. Move, turn or resize them together.',
                                                {'count': editor.chosen.length},
                                              )
                                            : !editor.selecting
                                            ? editor.chosen.isEmpty
                                                  ? tr(
                                                      'Tap a thing to move or change it, or pick a tool below.',
                                                    )
                                                  : tr(
                                                      'Drag the thing to move it. Tap beside it when done.',
                                                    )
                                            : tr('Tap a few things, or drag a box around them.'),
                                      ),
                              )
                            : Row(
                                children: [
                                  const SizedBox(width: 10),
                                  if (editor.boxed && !editor.allLocked)
                                    _Pick(
                                      label: tr('Icon'),
                                      spoken: tr('Change the icon'),
                                      onTap: () => unawaited(_pickHere(context, editor)),
                                      child: const _Make(Icons.emoji_emotions_outlined),
                                    ),
                                  _Lead(
                                    editor,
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
                                      Tool.stickers => switch (editor.single) {
                                        final Photo piece when piece.piece != null => _PieceTray(
                                          editor,
                                          piece,
                                          onToSticker: () => onToSticker(piece),
                                        ),
                                        final Photo photo => _PhotoTray(
                                          editor,
                                          photo,
                                          onCrop: () => onCrop(photo),
                                          onScissors: () => onScissors(photo),
                                        ),
                                        _ => _StickerTray(
                                          editor,
                                          onRecalls: editor.canRecall ? onRecalls : null,
                                          onMore: onMore,
                                          onCut: onCut,
                                          onPostage: onPostage,
                                        ),
                                      },
                                      Tool.frames => _FrameTray(editor, onMore: onMore),
                                      Tool.pens => _PenTray(
                                        editor,
                                        onStamp: settings ? () {} : onSettings,
                                      ),
                                      Tool.words => _WordTray(editor, onMore: onMore),
                                    },
                                  ),
                                ],
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: editor.chosen.isNotEmpty && !writing
                            ? _Choices(
                                editor,
                                onEnds: onSettings,
                                onCorners: onCorners,
                                onRemind: onRemind,
                              )
                            : _Tabs(
                                labels: [
                                  (Icons.back_hand_outlined, tr('Hand')),
                                  (Icons.highlight_alt_rounded, tr('Select')),
                                  (Icons.album_outlined, 'Washi'),
                                  (Icons.emoji_emotions_outlined, tr('Stickers')),
                                  (Icons.category_outlined, tr('Shapes')),
                                  (Icons.edit_outlined, tr('Pens')),
                                  (Icons.title_rounded, tr('Text')),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The other pages of the planner that are filled in already, in words; null when there are none.
String? _filledIn(int count) => switch (count) {
  0 => null,
  1 => tr('1 page you filled in already changes along.'),
  _ => tr('{count} pages you filled in already change along.', {'count': count}),
};

/// What's chosen is how all of its kind look, once that's sure.
Future<void> _alike(BuildContext context, CanvasEditor editor) async {
  final others = editor.shelf.current.pages
      .where((page) => planIn(page) != null && page != editor.shelf.page)
      .length;
  final sure = await surely(
    context,
    undo: true,
    title: tr('Make all of them look like this?'),
    action: tr('All alike'),
    points: [
      (
        Icons.auto_stories_outlined,
        [tr('On every page of this planner, also those to come.'), ?_filledIn(others)].join(' '),
      ),
      (
        Icons.format_paint_outlined,
        tr('Only the look changes. Where things are stays, and so does what you planned.'),
      ),
    ],
  );
  if (sure) await editor.alikeEverywhere();
}

/// On a page of a planner that's set out otherwise than the others: the next ones can be like
/// it, or this one like them again.
class _Arranged extends StatelessWidget {
  const _Arranged(this.editor);

  final CanvasEditor editor;

  /// It's to be seen on other pages than this one: said before, with how many there are.
  Future<void> _arrange(BuildContext context) async {
    final day = editor.day!;
    final after = editor.shelf.current.pages.where((page) {
      final at = planIn(page)?.$2;
      return at != null && at.isAfter(day);
    }).length;
    final sure = await surely(
      context,
      undo: true,
      title: tr('Use this arrangement?'),
      action: tr('Use this arrangement'),
      points: [
        (
          Icons.auto_stories_outlined,
          [
            tr('From {day} on, the pages are set out like this one.', {
              'day': spanInWords(context, editor.shelf.plans.eachOf(editor.shelf.current.id), day),
            }),
            ?_filledIn(after),
          ].join(' '),
        ),
        (
          Icons.history_rounded,
          tr('Pages before that stay as they are, and so does what you moved yourself on another.'),
        ),
        (
          Icons.push_pin_outlined,
          tr('Washi, stickers and pen stay on this page only. What you planned doesn’t change.'),
        ),
      ],
    );
    if (sure) await editor.arrangeNext();
  }

  Future<void> _plain(BuildContext context) async {
    final sure = await surely(
      context,
      undo: true,
      title: tr('This page back to the planner style?'),
      action: tr('Back to the planner style'),
      points: [
        (
          Icons.settings_backup_restore_rounded,
          tr('What you moved, coloured or took off here is as on the other pages again.'),
        ),
        (
          Icons.push_pin_outlined,
          tr('What you planned stays, and so do your own washi, stickers and pen.'),
        ),
        (Icons.auto_stories_outlined, tr('Only this page changes.')),
      ],
    );
    if (sure) await editor.plainAgain(all: true);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
    child: Row(
      spacing: 10,
      children: [
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 62),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: () => unawaited(_arrange(context)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('Use this arrangement')),
                  Text(
                    tr('for the pages from here on'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton.filledTonal(
          tooltip: tr('The whole page back to the planner style'),
          onPressed: () => unawaited(_plain(context)),
          icon: const Icon(Icons.settings_backup_restore_rounded),
          style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
        ),
      ],
    ),
  );
}

/// A few words in a row that's only so high: with large letters they get smaller again, so
/// none are cut off.
/// What's said about the things that are chosen, and below it a colour for all of them: they're
/// of several kinds, so there's no tool that has it.
class _Coloured extends StatelessWidget {
  const _Coloured(this.editor, this.said);

  final CanvasEditor editor;
  final Widget said;

  @override
  Widget build(BuildContext context) => editor.canPaint
      ? Column(
          children: [
            Expanded(child: said),
            _ColorRow(height: 48, chosen: editor.paintNow, onColor: editor.paintAll),
            const SizedBox(height: 2),
          ],
        )
      : said;
}

class _Explained extends StatelessWidget {
  const _Explained(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        width: box.maxWidth,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );
}

/// The start of the row: how the tool in hand is set, and the way to change that. For
/// stickers it's a photo to put on the page.
class _Lead extends StatelessWidget {
  const _Lead(this.editor, {required this.onTap});

  final CanvasEditor editor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final photo = editor.tool == Tool.stickers;
    final ink = photo ? colors.onPrimary : colors.onSurface;
    Widget dot(Color color, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0x383C230F)),
      ),
    );
    final style = switch (editor.single) {
      final Words words => words.style,
      _ => editor.wordStyle,
    };
    return Semantics(
      button: true,
      label: photo ? tr('Put a photo on the page') : tr('Settings'),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: photo ? colors.primary : colors.surfaceContainerHighest,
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
                        '${editor.widthNow.round()} mm',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ink),
                      ),
                      Tool.pens => dot(editor.inkNow, switch (editor.nibSizeNow) {
                        < 1 => 14,
                        1 => 20,
                        _ => 27,
                      }),
                      Tool.frames => dot(switch (editor.frameNow) {
                        final frame? => frame.filled ?? frame.line ?? editor.frameColor,
                        null => editor.frameColor,
                      }, 24),
                      Tool.words => dot(style.color, 24),
                    },
                  ),
                ),
                Text(
                  photo ? tr('Photo') : tr('Adjust'),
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

/// Widths, colours and so on of the tool in hand. None is higher than the dock: they take its
/// place, so the page stays in sight while something on it changes.
List<Widget> _settingsOf(
  CanvasEditor editor, {
  required VoidCallback onStamps,
  required VoidCallback onStamp,
  required VoidCallback onDone,
}) {
  if (editor.cornering) return _cornerSettings(editor, onDone);
  if (editor.selecting) return const [];
  final rows = <Widget>[
    ...switch (editor.tool) {
      Tool.washi => _washiSettings(editor),
      Tool.hand || Tool.stickers => const [],
      Tool.frames => [_FrameSettings(editor, onDone: onDone)],
      Tool.pens => _penSettings(editor, onStamps: onStamps, onStamp: onStamp),
      Tool.words => [_WordSettings(editor, onDone: onDone)],
    },
  ];
  // Those with more than one page of settings lay out the way out themselves.
  return switch (editor.tool) {
    Tool.words || Tool.frames => rows,
    _ => _besideDone(rows, onDone),
  };
}

/// The way out is at the end of the first of [rows]; the others have all the room there is.
List<Widget> _besideDone(List<Widget> rows, VoidCallback onDone) => [
  for (final (index, row) in rows.indexed)
    if (index > 0)
      row
    else
      Row(
        children: [
          Expanded(child: row),
          const SizedBox(width: 2),
          _DoneTick(onDone),
          const SizedBox(width: 8),
        ],
      ),
];

class _DoneTick extends StatelessWidget {
  const _DoneTick(this.onTap);

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tr('Done'),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: colors.tertiary,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 44,
            child: Icon(Icons.check_rounded, size: 24, color: colors.onTertiary),
          ),
        ),
      ),
    );
  }
}

/// A row that's seen whole: where a language needs more room, it all gets a little smaller.
Widget _whole(List<Widget> children, {double height = 46}) => Container(
  height: height,
  padding: const EdgeInsets.only(left: 12, right: 4),
  alignment: Alignment.centerLeft,
  child: FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: children),
  ),
);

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
    this.width = 66,
  });

  final double width;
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
            width: width,
            height: 74,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: 48,
                  width: width - 10,
                  child: Center(child: child),
                ),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ink),
                    ),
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

/// Picks with [first] in front, as it was when they came out: one that's tapped stays under
/// the finger.
class _AsOpened extends StatefulWidget {
  const _AsOpened(this.first, {required this.builder, super.key});

  final String? first;
  final Widget Function(String? first) builder;

  @override
  State<_AsOpened> createState() => _AsOpenedState();
}

class _AsOpenedState extends State<_AsOpened> {
  late final _first = widget.first;

  @override
  Widget build(BuildContext context) => widget.builder(_first);
}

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
      for (final own in editor.shelf.washi) own.id: tr('Your own'),
      for (final roll in allRolls) roll.id: roll.name,
    };
    // That of the strip that's chosen is in sight.
    return _AsOpened(
      key: ValueKey(editor.stripId),
      editor.hasTape ? editor.rollNow : null,
      builder: (first) => ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
        children: [
          _Pick(
            label: tr('Make'),
            spoken: tr('Your own washi'),
            onTap: onMake,
            child: const _Make(Icons.add_rounded),
          ),
          for (final id in _front([...names.keys], [?first, ...editor.recentRolls]))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _RollPick(
                editor,
                id,
                name: names[id]!,
                left: editor.left(id),
                on: id == editor.rollNow,
                onTap: () => editor.left(id) < 5 && !(editor.hasTape && editor.rollNow == id)
                    ? onRollEmpty(id)
                    : editor.pickRoll(id),
                onLongPress: ownWashi[id] == null ? null : () => onMake(ownWashi[id]),
              ),
            ),
          _More(onTap: onMore),
        ],
      ),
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
        pictures: editor.small,
        age: drawnAgain,
        news: editor.smalls,
      ),
    ),
  );
}

List<Widget> _washiSettings(CanvasEditor editor) => [
  _whole([
    for (final width in const [7.0, 15.0, 30.0])
      _Pill(
        label: '${width.round()} mm',
        on: (editor.widthNow - width).abs() < 0.5,
        field: true,
        onTap: () => editor.widenTape(width),
      ),
    if (!editor.hasTape)
      _Pill(
        icon: Icons.gesture_rounded,
        label: tr('Bends'),
        on: editor.bendy,
        field: true,
        onTap: () => editor.use(() => editor.bendy = !editor.bendy),
      ),
  ], height: 45),
  _row([
    for (final (at, label) in [(null, tr('Both ends')), (0, tr('First end')), (1, tr('Last end'))])
      _Pill(
        label: label,
        on: editor.endAt == at,
        field: true,
        onTap: () => editor.use(() => editor.endAt = at, keepChoice: true),
      ),
  ], height: 45),
  _row([
    for (final end in TapeEnd.values)
      _EndPick(
        end,
        roll: editor.rollNow,
        pictures: editor.small,
        news: editor.smalls,
        first: editor.endAt == 0,
        on: switch (editor.endAt) {
          0 => editor.endsNow.$1 == end,
          1 => editor.endsNow.$2 == end,
          // Two that differ are both told.
          _ => editor.endsNow.$1 == end || editor.endsNow.$2 == end,
        },
        onTap: () => editor.cutEnds(end),
      ),
  ], height: 52),
];

/// What the end of a strip can look like, on a piece of the roll in hand.
class _EndPick extends StatelessWidget {
  const _EndPick(
    this.end, {
    required this.roll,
    required this.pictures,
    required this.news,
    required this.first,
    required this.on,
    required this.onTap,
  });

  final TapeEnd end;
  final String roll;
  final Pictures pictures;
  final Listenable news;

  /// It's for where the strip begins: then that's at the left here as well.
  final bool first;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: switch (end) {
        TapeEnd.torn => tr('Torn'),
        TapeEnd.straight => tr('Straight'),
        TapeEnd.slant => tr('Slanted'),
        TapeEnd.slope => tr('Slanted the other way'),
        TapeEnd.ribbon => tr('Like a ribbon'),
        TapeEnd.point => tr('Pointed'),
        TapeEnd.round => tr('Round'),
        TapeEnd.teeth => tr('Zigzag'),
      },
      excludeSemantics: true,
      onTap: onTap,
      child: Center(
        child: Material(
          color: colors.surfaceContainerHighest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: on ? BorderSide(color: colors.primary, width: 2.5) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: CustomPaint(
              size: const Size(62, 48),
              painter: _EndPainter(end, roll, pictures, first: first, age: drawnAgain, news: news),
            ),
          ),
        ),
      ),
    );
  }
}

class _EndPainter extends CustomPainter {
  const _EndPainter(
    this.end,
    this.roll,
    this.pictures, {
    required this.first,
    required this.age,
    required Listenable news,
  }) : super(repaint: news);

  final TapeEnd end;
  final String roll;
  final Pictures pictures;
  final bool first;
  final int age;

  @override
  void paint(Canvas canvas, Size size) {
    final (from, to) = first ? (12.0, size.width + 20) : (-20.0, size.width - 12);
    final middle = size.height / 2;
    canvas.clipRect(Offset.zero & size);
    paintThing(
      canvas,
      Tape(
        id: '',
        roll: roll,
        width: 26,
        seed: 5,
        line: [Offset(from, middle), Offset(to, middle)],
        ends: first ? (end, TapeEnd.straight) : (TapeEnd.straight, end),
      ),
      pictures,
    );
  }

  @override
  bool shouldRepaint(_EndPainter old) =>
      old.end != end || old.roll != roll || old.first != first || old.age != age;
}

/// A roll of washi standing up, seen a little from above; the less is left, the thinner.
class _RollPainter extends CustomPainter {
  const _RollPainter(this.roll, this.left, {this.pictures, this.age = 0, Listenable? news})
    : super(repaint: news);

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
    if (ownWashi[roll] case final own? when left > 0) {
      paintPrint(
        canvas,
        own,
        Tape(id: '', roll: roll, width: 32, seed: 0, line: [Offset(-rx, 7), Offset(rx, 7)]),
      );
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
  const _StickerTray(
    this.editor, {
    required this.onRecalls,
    required this.onMore,
    required this.onCut,
    required this.onPostage,
  });

  final CanvasEditor editor;
  final VoidCallback onCut;
  final VoidCallback onPostage;
  final VoidCallback onMore;

  /// Null where a page doesn't come back.
  final VoidCallback? onRecalls;

  @override
  Widget build(BuildContext context) {
    final cut = {for (final one in editor.shelf.stickers.reversed) one.id: one};
    final all = _front([...cut.keys, ...allStickers], editor.recentStickers);
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
      children: [
        _Pick(
          label: tr('Cut out'),
          spoken: tr('Make a sticker from a photo'),
          onTap: onCut,
          child: const _Make(Icons.content_cut_rounded),
        ),
        _Pick(
          label: tr('Postage'),
          spoken: tr('Make from a photo'),
          onTap: onPostage,
          child: const _Make(Icons.local_post_office_outlined),
        ),
        if (onRecalls case final onRecalls?)
          _Pick(
            label: tr('Reminder'),
            spoken: tr('Take me back here'),
            onTap: onRecalls,
            child: const _Make(Icons.notifications_none_rounded),
          ),
        for (final id in all)
          SizedBox(
            width: 66,
            child: _StickerPick(
              editor,
              id,
              onTap: () => editor.addSticker(id, _ratioOf(editor, id)),
              onLongPress: () => _stickerSheet(context, editor, id),
            ),
          ),
        _More(onTap: onMore),
      ],
    );
  }
}

/// The looks for the photo that's chosen, each showing that photo.
class _PhotoTray extends StatelessWidget {
  const _PhotoTray(this.editor, this.photo, {required this.onCrop, required this.onScissors});

  final CanvasEditor editor;
  final Photo photo;
  final VoidCallback onCrop;
  final VoidCallback onScissors;

  @override
  Widget build(BuildContext context) => ListView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
    children: [
      if (photo.holes.isNotEmpty)
        _Pick(
          label: tr('Whole again'),
          width: 88,
          onTap: editor.closeHoles,
          child: const _Make(Icons.healing_rounded),
        ),
      _Pick(label: tr('Crop'), onTap: onCrop, child: const _Make(Icons.crop_rounded)),
      _Pick(
        label: tr('Cut out'),
        spoken: tr('Cut something out of this photo'),
        onTap: onScissors,
        child: const _Make(Icons.content_cut_rounded),
      ),
      for (final look in PhotoLook.values)
        _Pick(
          label: switch (look) {
            PhotoLook.print => tr('Print'),
            PhotoLook.polaroid => 'Polaroid',
            PhotoLook.taped => tr('Taped'),
            PhotoLook.corners => tr('Corners'),
            PhotoLook.plain => tr('Plain'),
            PhotoLook.round => tr('Rounded'),
          },
          on: look == photo.look,
          onTap: () => editor.dressPhoto(look: look),
          child: CustomPaint(
            size: const Size(48, 46),
            painter: _PhotoLookPainter(photo.dressed(look: look), editor.picture, drawnAgain),
          ),
        ),
    ],
  );
}

/// For what was cut out of a photo: back into it, a sticker of it, and its edge.
class _PieceTray extends StatelessWidget {
  const _PieceTray(this.editor, this.piece, {required this.onToSticker});

  final CanvasEditor editor;
  final Photo piece;
  final VoidCallback onToSticker;

  @override
  Widget build(BuildContext context) => ListView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
    children: [
      _Pick(
        label: tr('Put back'),
        width: 80,
        onTap: editor.putBack,
        child: const _Make(Icons.undo_rounded),
      ),
      _Pick(
        label: tr('To sticker'),
        width: 72,
        onTap: onToSticker,
        child: const _Make(Icons.bookmark_add_outlined),
      ),
      for (final edge in PieceEdge.values)
        _Pick(
          label: switch (edge) {
            PieceEdge.plain => tr('Plain'),
            PieceEdge.white => tr('White edge'),
            PieceEdge.torn => tr('Torn edge'),
          },
          width: 70,
          on: edge == piece.edge,
          onTap: () => editor.edgePiece(edge),
          child: CustomPaint(
            size: const Size(48, 40),
            painter: _PhotoLookPainter(piece.snipped(edge: edge), editor.picture, drawnAgain),
          ),
        ),
    ],
  );
}

class _PhotoLookPainter extends CustomPainter {
  const _PhotoLookPainter(this.photo, this.pictures, this.age);

  final Photo photo;
  final Pictures pictures;
  final int age;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / photo.size.width, size.height / photo.size.height);
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale);
    paintPhoto(canvas, photo, pictures(photo.picture));
  }

  @override
  bool shouldRepaint(_PhotoLookPainter old) =>
      old.photo.look != photo.look ||
      old.photo.picture != photo.picture ||
      old.photo.part != photo.part ||
      old.photo.tilt != photo.tilt ||
      old.photo.holes != photo.holes ||
      old.photo.piece != photo.piece ||
      old.photo.edge != photo.edge ||
      old.age != age;
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({
    required this.chosen,
    required this.onColor,
    this.colors = _colors,
    this.height = 50,
    super.key,
  });

  final Color? chosen;
  final List<Color> colors;
  final double height;
  final ValueChanged<Color> onColor;

  @override
  Widget build(BuildContext context) =>
      ColourRow(chosen: chosen, colors: colors, height: height, onColor: onColor);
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
        label: tr('Open box'),
        on: editor.boxing,
        onTap: () => editor.use(
          () => editor
            ..boxing = !editor.boxing
            ..shaping = false,
        ),
        child: const _Make(Icons.crop_din_rounded),
      ),
      _Pick(
        label: tr('Draw'),
        spoken: tr('A shape by hand'),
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
          editor: editor,
          onTap: () => editor
            ..boxing = false
            ..shaping = false
            ..addFrame(form),
        ),
      _More(onTap: onMore),
    ],
  );
}

/// The fill of a shape, and behind the button beside the tick the line around it.
class _FrameSettings extends StatefulWidget {
  const _FrameSettings(this.editor, {required this.onDone});

  final CanvasEditor editor;
  final VoidCallback onDone;

  @override
  State<_FrameSettings> createState() => _FrameSettingsState();
}

class _FrameSettingsState extends State<_FrameSettings> {
  /// It opens at what the shape has: one with a line around it at that line.
  late bool _edge = widget.editor.frameNow?.line != null;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: _besideDone([
      _whole([
        ..._edge ? _widths() : _blends(),
        const SizedBox(height: 26, child: VerticalDivider(width: 5, thickness: 1.5)),
        _Pill(
          icon: Icons.crop_square_rounded,
          spoken: tr('Outline'),
          on: _edge,
          field: true,
          onTap: () => setState(() => _edge = !_edge),
        ),
      ]),
      ..._edge ? _line() : _fill(),
    ], widget.onDone),
  );

  Blend? get _blend => _blendOf(widget.editor);

  List<Widget> _blends() => [
    for (final (lean, icon, label) in [
      (null, Icons.square_rounded, tr('One colour')),
      (Lean.down, Icons.south_rounded, tr('Blend downwards')),
      (Lean.across, Icons.east_rounded, tr('Blend sideways')),
      (Lean.slant, Icons.south_east_rounded, tr('Blend aslant')),
      (Lean.round, Icons.blur_circular_rounded, tr('Blend from the middle')),
    ])
      _Pill(
        icon: icon,
        spoken: label,
        on: _blend?.lean == lean,
        field: true,
        onTap: () => widget.editor.blendTo(
          lean == null ? null : (to: _blend?.to ?? const Color(0xFFFFE5A6), lean: lean),
        ),
      ),
  ];

  // The two colours of a blend belong together, one below the other.
  List<Widget> _fill() => [
    _ColorRow(
      key: const ValueKey('fill'),
      height: 47,
      chosen: switch (widget.editor.frameNow) {
        final frame? => frame.filled,
        null => widget.editor.frameColor,
      },
      onColor: widget.editor.colour,
    ),
    if (_blend case final blend?)
      _ColorRow(
        key: const ValueKey('blend'),
        height: 47,
        chosen: blend.to,
        onColor: (color) => widget.editor.blendTo((to: color, lean: blend.lean)),
      )
    else
      // So that the buttons stay under the finger that turns the blend off.
      const SizedBox(height: 47),
  ];

  ({Color? color, double wide}) get _now => switch (widget.editor.frameNow) {
    Frame(:final line, :final wide) => (color: line, wide: wide),
    null => (color: widget.editor.frameEdge, wide: widget.editor.frameWide),
  };

  List<Widget> _widths() => [
    _Pill(
      icon: Icons.block_rounded,
      spoken: tr('None'),
      on: _now.color == null,
      field: true,
      onTap: widget.editor.noEdge,
    ),
    for (final (wide, thick, label) in [
      (Frame.thinLine, 1.6, tr('Thin')),
      (1.2, 3.2, tr('Medium')),
      (2.4, 6.0, tr('Thick')),
      (4.0, 10.0, tr('Very thick')),
    ])
      _WidthPick(
        thick,
        label: label,
        on: _now.color != null && (_now.wide - wide).abs() < 0.05,
        onTap: () => widget.editor.edge(wide: wide),
      ),
  ];

  List<Widget> _line() {
    final editor = widget.editor;
    final frames = editor.chosenThings.whereType<Frame>();
    final only = frames.every((frame) => frame.filled == null);
    return [
      _ColorRow(
        key: const ValueKey('line'),
        height: 47,
        chosen: _now.color,
        onColor: (color) => editor.edge(color: color),
      ),
      if (frames.isEmpty)
        const SizedBox(height: 47)
      else
        _row([
          _Pill(
            label: tr('Fill and line'),
            on: frames.every((frame) => frame.filled != null && frame.line != null),
            field: true,
            onTap: () => editor.hollow(false),
          ),
          _Pill(
            label: tr('Only the line'),
            on: only,
            field: true,
            onTap: () => editor.hollow(true),
          ),
        ], height: 47),
    ];
  }
}

/// How wide a line is, by a piece of it.
class _WidthPick extends StatelessWidget {
  const _WidthPick(this.thick, {required this.label, required this.on, required this.onTap});

  final double thick;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? colors.primary : colors.surfaceContainerHighest,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Container(
                width: 22,
                height: thick,
                decoration: BoxDecoration(
                  color: on ? colors.onPrimary : colors.onSurface,
                  borderRadius: BorderRadius.circular(thick / 2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Of the shape that's chosen, or else of the next one.
Blend? _blendOf(CanvasEditor editor) => switch (editor.frameNow) {
  final frame? => frame.blend,
  null => editor.frameBlend,
};

class _FormPainter extends CustomPainter {
  const _FormPainter(this.form, this.color, this.blend, this.edge, this.wide);

  final FrameForm form;
  final Color color;
  final Blend? blend;
  final Color? edge;
  final double wide;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = frameOutline(form, Offset.zero & size, 4);
    canvas.drawPath(outline, fillOf(color, blend, Offset.zero & size));
    if (edge case final edge?) {
      canvas.drawPath(
        outline,
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = wide,
      );
    }
  }

  @override
  bool shouldRepaint(_FormPainter old) =>
      old.color != color ||
      old.form != form ||
      old.blend != blend ||
      old.edge != edge ||
      old.wide != wide;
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
  const _LinePainter(
    this.nib,
    this.color, {
    this.print,
    this.pictures,
    this.age = 0,
    Listenable? news,
  }) : super(repaint: news);

  final Pictures? pictures;
  final int age;

  final Nib nib;
  final Color color;
  final String? print;

  @override
  void paint(Canvas canvas, Size size) {
    paintNib(canvas, size, nib, color, print: print, pictures: pictures);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.nib != nib || old.color != color || old.print != print || old.age != age;
}

class _PenTray extends StatelessWidget {
  const _PenTray(this.editor, {required this.onStamp});

  final CanvasEditor editor;

  /// To choose what's on the stamp.
  final VoidCallback onStamp;

  @override
  Widget build(BuildContext context) => _row(height: 86, inset: 6, [
    for (final nib in const [
      Nib.pencil,
      Nib.pen,
      Nib.fountain,
      Nib.brush,
      Nib.paint,
      Nib.marker,
      Nib.crayon,
      Nib.sponge,
      Nib.stamp,
      Nib.dashes,
      Nib.neon,
      Nib.soft,
      Nib.glossy,
    ])
      _PenPick(
        label: nibLabel(nib),
        on: !editor.erasingNow && editor.nibNow == nib,
        onTap: () {
          editor.use(
            () => editor
              ..nib = nib
              ..selecting = false
              ..erasing = false,
          );
          if (nib == Nib.stamp) onStamp();
        },
        child: CustomPaint(
          size: const Size(60, 34),
          painter: _LinePainter(
            nib,
            editor.inks[nib]!,
            print: nib == Nib.stamp ? editor.stampPrint : null,
            pictures: editor.small,
            age: drawnAgain,
            news: editor.smalls,
          ),
        ),
      ),
    _PenPick(
      label: tr('Erase'),
      on: editor.erasingNow,
      onTap: () => editor.use(
        () => editor
          ..erasing = true
          ..selecting = false,
      ),
      child: const SizedBox(height: 34, child: Icon(Icons.auto_fix_normal_rounded, size: 26)),
    ),
  ]);
}

List<Widget> _penSettings(
  CanvasEditor editor, {
  required VoidCallback onStamps,
  required VoidCallback onStamp,
}) => [
  if (editor.nibNow == Nib.stamp && !editor.erasingNow)
    _AsOpened(
      editor.stampNow,
      builder: (first) => _row(height: 80, [
        _Pick(
          label: tr('Make'),
          spoken: tr('Make a stamp from a photo'),
          onTap: onStamp,
          child: const _Make(Icons.add_a_photo_outlined),
        ),
        for (final print in _front(
          [..._dateStamps, ...editor.shelf.stamps, ...allStickers],
          [?first, ...editor.recentStamps],
        ))
          _StampPick(
            editor,
            print,
            onTap: () => editor.pickStamp(print),
            onLongPress: (context) => _stampSheet(context, editor, print),
          ),
        _More(onTap: onStamps),
      ]),
    ),
  if (editor.nibNow == Nib.stamp && !editor.erasingNow)
    Row(
      children: [
        const SizedBox(width: 12),
        for (final dot in _sizes(editor, 46))
          Padding(padding: const EdgeInsets.only(right: 4), child: dot),
        Expanded(
          child: _ColorRow(chosen: editor.inkNow, onColor: editor.inkColour),
        ),
      ],
    )
  else ...[
    _row(_sizes(editor, 60)),
    _ColorRow(chosen: editor.inkNow, onColor: editor.inkColour),
  ],
];

List<Widget> _sizes(CanvasEditor editor, double width) => [
  for (final (size, dot, label) in [
    (0.6, 6.0, tr('Thin')),
    (1.0, 11.0, tr('Medium')),
    (1.8, 18.0, tr('Thick')),
  ])
    _Pill(
      icon: null,
      label: null,
      spoken: label,
      on: (editor.nibSizeNow - size).abs() < 0.05,
      field: true,
      onTap: () => editor.widenInk(size),
    ).withDot(dot, width: width, on: (editor.nibSizeNow - size).abs() < 0.05),
];

const _dateStamps = ['round', 'bar'];

class _StampPick extends StatelessWidget {
  const _StampPick(this.editor, this.stamp, {required this.onTap, this.onLongPress});

  final void Function(BuildContext context)? onLongPress;

  final CanvasEditor editor;
  final String stamp;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final on = editor.stampNow == stamp;
    final date = _dateStamps.contains(stamp);
    return Semantics(
      button: true,
      selected: on,
      label: date ? tr('Date stamp') : tr('Ink stamp'),
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: on ? BorderSide(color: colors.primary, width: 2.5) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress == null ? null : () => onLongPress!(context),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: RepaintBoundary(
              child: CustomPaint(
                size: const Size(48, 48),
                painter: _LinePainter(
                  Nib.stamp,
                  editor.inks[Nib.stamp]!,
                  print: date ? '$stamp:${stampedDay(DateTime.now())}' : stamp,
                  pictures: editor.small,
                  age: drawnAgain,
                  news: editor.smalls,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension on Widget {
  Widget withDot(double size, {required double width, required bool on}) => Builder(
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(width: width, child: this),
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

class _WordTray extends StatefulWidget {
  const _WordTray(this.editor, {required this.onMore});

  final CanvasEditor editor;
  final VoidCallback onMore;

  @override
  State<_WordTray> createState() => _WordTrayState();
}

class _WordTrayState extends State<_WordTray> {
  /// As they were when they came out: one that's tapped stays under the finger.
  late List<String> _fonts;
  String? _first, _tapped;
  int _anew = 0;

  void _inOrder(String now) {
    if (now == _first) return;
    _first = now;
    if (now == _tapped) return;
    _tapped = null;
    _anew++;
    _fonts = _front(
      [
        ...ownFonts,
        for (final (_, fonts) in fontGroups)
          for (final font in fonts)
            if (!ownFonts.contains(font)) font,
      ],
      [now, ...widget.editor.recentFonts],
    );
  }

  Future<void> _use(String font) async {
    _tapped = font;
    final here = await widget.editor.useFont(font);
    if (!here && mounted) {
      widget.editor.tell(
        tr('The font couldn\'t be fetched. The first time it needs the internet.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final words = _wordsOf(editor);
    final style = words?.style ?? editor.wordStyle;
    _inOrder(style.font);
    final said = words == null ? '' : editor.saidBy(words).trim().split('\n').first;
    return ListView.builder(
      key: ValueKey(_anew),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(4, 6, 10, 6),
      itemCount: _fonts.length + 2,
      itemBuilder: (context, index) => switch (index) {
        0 => _Pick(
          label: words == null ? tr('Write') : tr('Edit'),
          onTap: () => words == null ? editor.beginWords(null) : editor.editWords(words),
          child: const _Make(Icons.edit_rounded),
        ),
        1 => _Pick(
          label: tr('All fonts'),
          width: 72,
          onTap: widget.onMore,
          child: const _Make(Icons.font_download_outlined),
        ),
        _ => _fontPick(_fonts[index - 2], on: style.font, said: said),
      },
    );
  }

  Widget _fontPick(String font, {required String on, required String said}) => _Pick(
    label: fontLabel(font),
    width: 86,
    on: font == on,
    onTap: () => unawaited(_use(font)),
    child: _FontSample(font, said.isEmpty ? 'Abc' : said, scaled: false),
  );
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
                  decoration: InputDecoration(hintText: tr('Write here')),
                  onChanged: onChanged,
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: onDone,
                child: Text(tr('Done')),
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
          tr('Aw, this washi is finished!'),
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
            tr('You used all 2 m. What you stuck on stays in your journal.'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, height: 1.35),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(
            tr('Go on with another'),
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
                tr('With PRO, no washi ever runs out.'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w700),
              ),
              FilledButton(onPressed: onPro, child: Text(tr('See snailog PRO'))),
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
  const _PaperSheet(
    this.editor, {
    required this.onKeep,
    required this.onPhoto,
    required this.onMix,
    required this.onUsed,
    required this.onRecall,
  });

  final CanvasEditor editor;
  final MixColour onMix;
  final VoidCallback onUsed;

  /// The day it comes back on.
  final VoidCallback onRecall;
  final VoidCallback onKeep;
  final void Function([PhotoPaper? old]) onPhoto;

  @override
  State<_PaperSheet> createState() => _PaperSheetState();
}

class _PaperSheetState extends State<_PaperSheet> {
  int _count = 1;
  final Map<String, List<Thing>> _things = {};

  /// Of one's own the first ones are in the row, the others one tap further.
  static const _inRow = 10;

  /// Everything of a row, over this sheet.
  Future<void> _all(Widget Function(BuildContext context) build) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) =>
        SizedBox(height: MediaQuery.sizeOf(context).height * 0.86, child: build(context)),
  );

  Widget _paper(int index, PhotoPaper paper) {
    final editor = widget.editor;
    return _Small(
      label: tr('Photo {number}', {'number': index + 1}),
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
        pictures: editor.small,
        news: editor.smalls,
        height: 72,
      ),
    );
  }

  Widget _layout(Layout layout, {VoidCallback? before}) => _Small(
    label: layout.name,
    onTap: () {
      before?.call();
      Navigator.pop(context);
      unawaited(widget.editor.layOutOwn(layout, count: _count));
    },
    onLongPress: () => _drop(layout),
    child: LeafThumb(
      leaf: _leaf(layout.id, () => layout.on(widget.editor.book.page)),
      size: widget.editor.book,
      pictures: widget.editor.small,
      news: widget.editor.smalls,
    ),
  );

  Widget _ready(Skeleton skeleton, {VoidCallback? before}) => _Small(
    label: skeleton.label,
    onTap: () {
      before?.call();
      Navigator.pop(context);
      unawaited(widget.editor.layOut(skeleton, count: _count));
    },
    child: LeafThumb(
      leaf: _leaf(
        '${skeleton.name} ${widget.editor.paper.isDark}',
        () => skeleton.build(widget.editor.book.page, widget.editor.lines),
      ),
      size: widget.editor.book,
      pictures: widget.editor.small,
      news: widget.editor.smalls,
    ),
  );

  Future<void> _allLayouts() => _all(
    (over) => ListenableBuilder(
      listenable: widget.editor,
      builder: (_, _) {
        void before() => Navigator.pop(over);
        final groups = <(String, List<Object>)>[
          (tr('Your own'), widget.editor.shelf.layouts),
          (tr('From snailog'), Skeleton.values),
        ];
        return _AllSheet<Object>(
          pick: (one) => one is Layout
              ? _layout(one, before: before)
              : _ready(one as Skeleton, before: before),
          title: tr('Laid out ahead'),
          width: 130,
          height: 160,
          kinds: groups,
          groups: groups,
        );
      },
    ),
  );

  /// How a layout looks on the paper that's chosen now.
  Leaf _leaf(String id, List<Thing> Function() build) =>
      Leaf(paper: widget.editor.paper, things: _things[id] ??= build());

  Future<void> _drop(Layout layout) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete “{name}”?', {'name': layout.name})),
        content: Text(tr('Pages made with it stay as they are.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Delete'))),
        ],
      ),
    );
    if (sure != true) return;
    await widget.editor.shelf.dropLayout(layout);
    // The sheet with all of them shows it too.
    if (mounted) widget.editor.use(() {}, keepChoice: true);
  }

  static Widget _part(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
    child: Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
  );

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
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
            child: Row(
              children: [
                Expanded(child: Text(tr('Paper'), style: _heading(context))),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onUsed();
                  },
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.checklist_rounded),
                  label: Text(tr('What was used')),
                ),
              ],
            ),
          ),
          if (editor.canRecall)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: _RecallRow(
                editor.recallsHere,
                onTap: () {
                  Navigator.pop(context);
                  widget.onRecall();
                },
              ),
            ),
          // What the paper is: a colour, or one of the photos.
          _part(tr('Colour or photo')),
          MixesHere(
            // On the page itself, with this out of the way.
            mix: (start, {required own, required onColor}) {
              Navigator.pop(context);
              widget.onMix(start, own: own, onColor: onColor);
            },
            child: _ColorRow(
              colors: _papers,
              chosen: editor.paper.photo == null ? editor.paper.color : null,
              onColor: (color) => editor.usePaper(editor.paper.withColor(color)),
            ),
          ),
          SizedBox(
            height: 128,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _Small(
                  label: tr('From a photo'),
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
                  if (index < _inRow || editor.paper.photo == paper.id) _paper(index, paper),
                if (editor.shelf.papers.length > _inRow)
                  _More(
                    onTap: () => _all(
                      (over) => _allPapers(
                        editor,
                        onPaper: (paper) {
                          Navigator.pop(over);
                          editor.usePaper(editor.paper.withPhoto(paper.id));
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // And what's printed on it.
          _part(tr('Dots and lines')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                for (final ruling in Ruling.values)
                  Expanded(
                    child: _Small(
                      label: rulingLabel(ruling),
                      on: editor.paper.ruling == ruling,
                      onTap: () => editor.usePaper(editor.paper.withRuling(ruling)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CustomPaint(
                          size: const Size(double.infinity, 46),
                          painter: _RulingPainter(editor, editor.paper.withRuling(ruling)),
                          foregroundPainter: const _RimPainter(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // A page of a planner is that already.
          if (editor.day == null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
              child: Text(tr('Laid out ahead'), style: _heading(context)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                tr(
                  'Set out the boxes now, fill them any time. “Save this page” keeps the page that’s open.',
                ),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
              child: Text(
                tr('On how many pages?'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            _row([
              for (final count in const [1, 4, 7])
                _Pill(
                  label: count == 1 ? tr('One page') : tr('{count} pages', {'count': count}),
                  on: _count == count,
                  field: true,
                  onTap: () => setState(() => _count = count),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Text(switch (_count) {
                4 => tr('4 pages in a row with the same layout, for 4 weeks say.'),
                7 => tr('7 pages in a row with the same layout, for 7 days say.'),
                _ => tr('Just one page.'),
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
                    label: tr('Save this page'),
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
                  for (final layout in editor.shelf.layouts.take(_inRow)) _layout(layout),
                  if (editor.shelf.layouts.length > _inRow) _More(onTap: _allLayouts),
                  for (final skeleton in Skeleton.values.take(_inRow)) _ready(skeleton),
                  _More(onTap: _allLayouts),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A thin line around something light, that's hard to see on white.
class _RimPainter extends CustomPainter {
  const _RimPainter();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), const Radius.circular(9.5)),
    Paint()
      ..color = const Color(0x333C230F)
      ..style = PaintingStyle.stroke,
  );

  @override
  bool shouldRepaint(_RimPainter old) => false;
}

/// A bit of paper from nearby, to see what's printed on it.
class _RulingPainter extends CustomPainter {
  _RulingPainter(this.editor, this.paper) : super(repaint: editor.smalls);

  final CanvasEditor editor;
  final Paper paper;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..scale(2.6)
      // Not where the page is bound, nor above its first line.
      ..translate(-14, -31);
    paintPaper(canvas, editor.book.page, paper, editor.small);
  }

  @override
  bool shouldRepaint(_RulingPainter old) => old.paper != paper;
}

class _Small extends StatelessWidget {
  const _Small({
    required this.label,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.on = false,
    super.key,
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
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The books on the shelf, and the pages of the open one.
class _BooksSheet extends ConsumerStatefulWidget {
  const _BooksSheet(this.editor);

  final CanvasEditor editor;

  @override
  ConsumerState<_BooksSheet> createState() => _BooksSheetState();
}

class _BooksSheetState extends ConsumerState<_BooksSheet> with _Makers {
  bool _ready = false;
  int? _group;
  String _wanted = '';

  CanvasEditor get _editor => widget.editor;
  @override
  CanvasEditor get _maker => widget.editor;
  Shelf get _shelf => widget.editor.shelf;

  /// What was just done to a page, and the way back: a snack bar would be behind this.
  (String, Undo)? _did;

  /// The one that's open, then the most used. They stay in their places while this is open.
  late final List<String> _order = [
    _shelf.book,
    for (final book in booksByUse(_shelf))
      if (book.id != _shelf.book) book.id,
  ];

  /// Planners have a place of their own: they aren't between the journals here either.
  bool get _planner => _shelf.isPlanner(_shelf.current);
  List<Book> get _same => _planner ? _shelf.planners : _shelf.journals;

  List<Book> get _books {
    final place = {for (final (index, id) in _order.indexed) id: index};
    int of(Book book) => place[book.id] ?? _order.length;
    return _named(_same..sort((a, b) => of(a).compareTo(of(b))), _wanted);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  /// The page that's open as it is now, before all of them are shown.
  Future<void> _read() async {
    await _editor.save();
    if (mounted) setState(() => _ready = true);
  }

  Future<Book?> _toCover([Book? old]) => Navigator.push<Book>(
    context,
    MaterialPageRoute(builder: (_) => _BookPage(_editor, old: old)),
  );

  Future<void> _make() async {
    await _editor.save();
    if (!mounted) return;
    final before = _shelf.book;
    await (_planner
        ? Navigator.push<Book>(context, MaterialPageRoute(builder: (_) => _NewPlannerPage(_editor)))
        : _toCover());
    // Made, and maybe left with the back button.
    if (_shelf.book == before) return;
    await _editor.load();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _change() async {
    await _toCover(_shelf.current);
    if (mounted) setState(() {});
  }

  /// What's done to a page while one of them is open: that one is kept first, and read again
  /// if it was about it.
  Future<void> _to(String page, Future<(String, Undo)?> Function() change) async {
    if (!await _editor.save() || !mounted) return;
    final (book, open) = (_shelf.book, _shelf.page);
    final did = await change();
    if (did == null) return;
    if (page == open || (_shelf.book, _shelf.page) != (book, open)) await _editor.load();
    if (!mounted) return;
    setState(() => _did = did);
    unawaited(_read());
  }

  Future<void> _back(Undo undo) async {
    if (!await _editor.save()) return;
    setState(() => _did = null);
    if (!mounted) return;
    await _done(undo);
    await _editor.load();
    if (mounted) unawaited(_read());
  }

  /// When it comes back; of several days, the next one.
  Future<(String, Undo)?> _recall(String page) async {
    final now = _toCome(_shelf, page).firstOrNull;
    final asked = await _askWhen(context, _shelf, page, now: now);
    if (asked == null || !mounted) return null;
    final one = asked.one;
    final undo = await _stored(context, () => _shelf.changeRecall(now ?? one!, one));
    if (one != null && mounted) await askToRing(ref);
    return undo == null ? null : (_nowSaid(one), undo);
  }

  Future<void> _options(Book book, String page, int number) async {
    Future<(String, Undo)?> bring({required bool copy}) => Navigator.push<(String, Undo)>(
      context,
      MaterialPageRoute(builder: (_) => _PlacePage(_editor, book, [page], copy: copy)),
    );
    final chosen = await showModalBottomSheet<Future<(String, Undo)?> Function()>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            _PageTitle(_shelf, page, number: number, size: book.size),
            _Doings([
              (
                _shelf.tabOf(page) == null ? Icons.bookmark_border_rounded : Icons.bookmark_rounded,
                _shelf.tabOf(page) == null ? tr('Mark') : tr('Edit tab'),
                () => Navigator.pop(context, () async {
                  final did = await _markPages(book, [page]);
                  if (mounted) setState(() {});
                  return did == null || did.$1 != null ? null : (tr('The tab is off.'), did.$2);
                }),
              ),
              if (planIn(page) == null)
                (
                  Icons.drive_file_move_outline,
                  tr('Move'),
                  () => Navigator.pop(context, () => bring(copy: false)),
                ),
              (
                Icons.copy_rounded,
                tr('Copy'),
                () => Navigator.pop(context, () => bring(copy: true)),
              ),
              if (planIn(page) == null)
                (
                  Icons.delete_outline_rounded,
                  tr('Bin'),
                  () => Navigator.pop(context, () async {
                    final here = this.context;
                    if (!await _sureToBin(here, _shelf, [page], [number])) return null;
                    if (!here.mounted) return null;
                    final shown = _shelf.postWith(page)?.isShown ?? false;
                    final undo = await _stored(here, () => _shelf.throwPages([page]));
                    return undo == null ? null : (_binned([number], shown: shown), undo);
                  }),
                ),
            ]),
            // One of a planner has its own bells.
            if (planIn(page) == null)
              _RecallRow(
                _toCome(_shelf, page),
                onTap: () => Navigator.pop(context, () => _recall(page)),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) await _to(page, chosen);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final book = _shelf.current;
    final count = book.pages.length;
    // It begins where the page is that's open.
    final group = _PageGroups.within(
      _group ?? math.max(0, book.pages.indexOf(_shelf.page)) ~/ _PageGroups.each,
      count,
    );
    final many = _same.length >= _manyBooks;
    final marked = _shelf.markedIn(book).isNotEmpty;
    final books = _books;
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (many)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: SearchBox(
                hint: _planner ? tr('Search planners') : tr('Search journals'),
                onChanged: (wanted) => setState(() => _wanted = wanted),
              ),
            ),
          SizedBox(
            height: 166,
            child: ListView.builder(
              // What's found begins at the left.
              key: ValueKey(_wanted),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: books.length + 1,
              itemBuilder: (_, index) {
                if (index == books.length) {
                  return _Small(
                    label: _planner ? tr('New planner') : tr('New book'),
                    onTap: _make,
                    child: const SizedBox(
                      height: 100,
                      width: 70,
                      child: Center(child: _Make(Icons.add_rounded)),
                    ),
                  );
                }
                final one = books[index];
                return _Small(
                  key: ValueKey(one.id),
                  label: one.name,
                  on: one == book,
                  onTap: () async {
                    if (one == book) return;
                    await _editor.open(one.id, one.pages.first);
                    if (!mounted) return;
                    setState(() => _group = null);
                    unawaited(_read());
                  },
                  child: _Cover(_editor, one),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(
              children: [
                Expanded(child: Text(book.name, style: _heading(context))),
                IconButton(
                  tooltip: tr('Edit the book'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _change,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
            child: Text(
              [
                tr('Pages: {count}.', {'count': book.pages.length}),
                tr('Hold a page to mark, move, copy or throw it away.'),
              ].join(' '),
              style: theme.textTheme.bodyLarge,
            ),
          ),
          if (_did case (final text, final undo))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Semantics(
                liveRegion: true,
                child: Material(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                    child: Row(
                      children: [
                        Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
                        TextButton(onPressed: () => _back(undo), child: Text(tr('Undo'))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (count > _PageGroups.each)
            _PageGroups(
              count: count,
              group: group,
              about: _monthsOf(context, _shelf, book.pages),
              onGroup: (group) => setState(() => _group = group),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Wrap(
              children: [
                for (final (index, page)
                    in book.pages.indexed.skip(group * _PageGroups.each).take(_PageGroups.each))
                  _Small(
                    label: '${index + 1}',
                    on: page == _shelf.page,
                    onTap: () {
                      Navigator.pop(context);
                      if (page != _shelf.page) unawaited(_editor.open(book.id, page));
                    },
                    onLongPress: () => _options(book, page, index + 1),
                    child: SizedBox(
                      width: 112 * book.size.width / book.size.height,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (marked) _TabRoom(_shelf.tabOf(page), small: true),
                          SizedBox(
                            height: 112,
                            width: double.infinity,
                            child: _ready ? _PageThumb(_shelf, page, book.size) : null,
                          ),
                        ],
                      ),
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
