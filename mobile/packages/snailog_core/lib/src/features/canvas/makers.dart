part of 'canvas_page.dart';

/// What [put] gives once it's on the phone. Null when that can't be done, which is said then:
/// mostly there's no room left.
Future<R?> _stored<R extends Object>(BuildContext context, Future<R> Function() put) async {
  final tell = voiceOf(context);
  try {
    return await put();
  } on Object catch (error) {
    debugPrint('journal: not kept: $error');
    tell(notKept);
    return null;
  }
}

/// Making things of one's own out of photos and stickers: from the page of a journal, and
/// from the collection. Each gives what was made, or null; what's free has its limits here.
mixin _Makers<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  CanvasEditor get _maker;

  /// What's open right now: someone can have become a member a moment ago, on another page.
  bool get _pro => _maker.pro = ref.read(hasEverythingProvider);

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

  Future<void> _sheet(Widget Function(BuildContext context) build) => _asked<void>(build);

  /// The same, for what gives something.
  Future<A?> _asked<A>(Widget Function(BuildContext context) build) => showModalBottomSheet<A>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
      child: build(context),
    ),
  );

  /// Whether [change] is on the phone now; it's said when it isn't.
  Future<bool> _done(Future<void> Function() change) async =>
      await _stored(context, () => change().then((_) => true)) ?? false;

  /// For whoever asks to dispose of.
  Future<ui.Image?> _photo(int width) async {
    final file = await pickItemPhoto(context);
    if (file == null || !mounted) return null;
    try {
      final photo = await photoOf(await file.readAsBytes(), width);
      if (mounted) return photo;
      photo.dispose();
    } on Object catch (error) {
      debugPrint('journal: photo can’t be opened: $error');
      if (mounted) say(context, tr('This photo can’t be opened.'));
    }
    return null;
  }

  /// A thing cut out of a photo.
  Future<CutSticker?> _newSticker() async {
    final photo = await _photo(1100);
    if (photo == null || !mounted) return null;
    final cut = await Navigator.push<CutOut>(
      context,
      MaterialPageRoute(builder: (_) => CutPage(photo, known: _maker.shelf.knownTags)),
    );
    photo.dispose();
    if (cut == null || !mounted) return null;
    final shelf = _maker.shelf;
    return _stored(context, () async {
      final sticker = await shelf.addSticker(cut.png, cut.ratio);
      if (cut.tags.isNotEmpty) await shelf.retag(sticker.id, cut.tags);
      return sticker;
    });
  }

  /// Postage stamps out of one photo: one for each frame that was put on it.
  Future<List<CutSticker>?> _newPostage() async {
    int room() => _pro
        ? PostagePage.most
        : CanvasLimits.freePostage -
              _maker.shelf.stickers.where((one) => one.isPostage && !isTaken(one.id)).length;
    Future<void> full() => _needsPro(
      tr('Up to {count} postage stamps are free', {'count': CanvasLimits.freePostage}),
      tr(
        'With PRO you can make as many as you like. Or hold one of yours to delete it and make another.',
      ),
    );
    if (room() < 1) {
      await full();
      return null;
    }
    final photo = await _photo(1500);
    if (photo == null || !mounted) return null;
    final made = await Navigator.push<List<CutOut>>(
      context,
      MaterialPageRoute(
        builder: (_) => PostagePage(photo, known: _maker.shelf.knownTags, room: room, onFull: full),
      ),
    );
    photo.dispose();
    if (made == null || made.isEmpty || !mounted) return null;
    final shelf = _maker.shelf;
    final all = <CutSticker>[];
    await _done(() async {
      for (final one in made) {
        final stamp = await shelf.addSticker(one.png, one.ratio, postage: true);
        all.add(stamp);
        if (one.tags.isNotEmpty) await shelf.retag(stamp.id, one.tags);
      }
    });
    // There can have been room for some of them.
    return all.isEmpty ? null : all;
  }

  /// A photo of something stamped or drawn, as a stamp to use.
  Future<String?> _newStamp() async {
    final editor = _maker;
    if (!_pro &&
        editor.shelf.stamps.where((id) => !isTaken(id)).length >= CanvasLimits.freeStamps) {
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
    final made = await Navigator.push<MadeStamp>(
      context,
      MaterialPageRoute(
        builder: (_) => StampPage(
          photo,
          color: editor.inks[Nib.stamp]!,
          known: editor.shelf.knownTags,
          onPhoto: () => _photo(900),
        ),
      ),
    );
    if (made == null || !mounted) return null;
    return _stored(context, () async {
      final id = await editor.shelf.addStamp(made.png);
      if (made.tags.isNotEmpty) await editor.shelf.retag(_stampTag(id), made.tags);
      return id;
    });
  }

  Future<String?> _newWashi([OwnWashi? old]) async {
    final editor = _maker;
    if (old == null &&
        !_pro &&
        editor.shelf.washi.where((one) => !isTaken(one.id)).length >= CanvasLimits.freeWashi) {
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
    if (old == null && !_pro && editor.shelf.papers.length >= CanvasLimits.freePapers) {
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
