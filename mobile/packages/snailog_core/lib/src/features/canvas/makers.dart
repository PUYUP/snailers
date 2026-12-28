part of 'canvas_page.dart';

/// Making things of one's own out of photos and stickers: from the page of a journal, and
/// from the collection. Each gives what was made, or null; what's free has its limits here.
mixin _Makers<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  CanvasEditor get _maker;

  /// The try-out can be built to feel what's free, while PRO isn't on sale yet.
  bool _everything(bool pro) => pro && !AppConfig.canvasAsFree;

  Future<void> _pagesFull() => _needsPro(
    tr('All 20 free pages are used'),
    tr('With PRO your journals have no end. The pages you have stay yours.'),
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

  Future<ui.Image?> _photo(int width) async {
    final file = await pickItemPhoto(context);
    if (file == null || !mounted) return null;
    final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: width);
    final photo = (await codec.getNextFrame()).image;
    if (mounted) return photo;
    photo.dispose();
    return null;
  }

  /// A thing cut out of a photo.
  Future<CutSticker?> _newSticker() async {
    final photo = await _photo(1100);
    if (photo == null || !mounted) return null;
    final cut = await Navigator.push<CutOut>(
      context,
      MaterialPageRoute(builder: (_) => CutPage(photo)),
    );
    if (cut == null || !mounted) return null;
    return _maker.shelf.addSticker(cut.png, cut.ratio);
  }

  /// A photo of something stamped or drawn, as a stamp to use.
  Future<String?> _newStamp() async {
    final editor = _maker;
    if (!editor.pro && editor.shelf.stamps.length >= CanvasLimits.freeStamps) {
      await _needsPro(
        tr('You made your 2 stamps'),
        tr(
          'With PRO you can make as many as you like. Or hold one of yours to delete it and make another.',
        ),
      );
      return null;
    }
    final photo = await _photo(900);
    if (photo == null || !mounted) return null;
    final png = await Navigator.push<List<int>>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            StampPage(photo, color: editor.inks[Nib.stamp]!, onPhoto: () => _photo(900)),
      ),
    );
    if (png == null || !mounted) return null;
    return editor.shelf.addStamp(png);
  }

  Future<String?> _newWashi([OwnWashi? old]) async {
    final editor = _maker;
    if (old == null && !editor.pro && editor.shelf.washi.length >= CanvasLimits.freeWashi) {
      await _needsPro(
        tr('You made your 2 washi'),
        tr('With PRO you can make as many as you like. Hold one of yours to change it.'),
      );
      return null;
    }
    if (!mounted) return null;
    return Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => _WashiMaker(editor, old: old)),
    );
  }

  Future<String?> _newPaper([PhotoPaper? old]) async {
    final editor = _maker;
    if (old == null && !editor.pro && editor.shelf.papers.length >= CanvasLimits.freePapers) {
      await _needsPro(
        tr('You made your 2 papers'),
        tr('With PRO you can make as many as you like. Hold one of yours to change it.'),
      );
      return null;
    }
    final photo = old == null ? await _photo(1300) : null;
    if ((old == null && photo == null) || !mounted) return null;
    return Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => _PaperMaker(editor, photo: photo, old: old, onPhoto: () => _photo(1300)),
      ),
    );
  }
}
