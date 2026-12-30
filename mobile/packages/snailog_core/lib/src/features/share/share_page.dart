import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/packs/pack.dart';
import '../../ui/say.dart';
import '../../ui/studio.dart';
import '../../ui/washi.dart';
import '../book/book_maker.dart' show packPage;
import '../collection/presentation/item_steps.dart' show itemBar;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../modules/hobbies.dart';
import '../pro/pro_status.dart';
import 'share_look.dart';
import 'shared_picture.dart';
import 'share_studio.dart';

typedef SharedFile = ({Uint8List bytes, String name});

/// Hands pictures to the phone's own share sheet, all at once: slides on Instagram, an album
/// on WhatsApp, or saving them.
final sharePicturesProvider = Provider<Future<void> Function(List<SharedFile> files, Rect? from)>(
  (_) =>
      (files, from) => SharePlus.instance.share(
        ShareParams(
          files: [
            for (final (:bytes, :name) in files)
              XFile.fromData(
                bytes,
                mimeType: name.endsWith('.png') ? 'image/png' : 'image/jpeg',
                name: name,
              ),
          ],
          fileNameOverrides: [for (final file in files) file.name],
          sharePositionOrigin: from,
        ),
      ),
);

/// A photo or a page that can be shared.
class ShareItem {
  const ShareItem({
    required this.label,
    required this.aspectRatio,
    required this.thumb,
    required this.picture,
    this.file,
    this.whole,
  });

  /// Read aloud: 'Photo 2', 'Page 14'.
  final String label;
  final double aspectRatio;

  /// In small, as wide and high as there's room.
  final WidgetBuilder thumb;

  /// As sharp as it's shared. The same one each time it's asked for.
  final ImageProvider Function(BuildContext context) picture;

  /// What the file is called when it's shared as it is.
  final String? file;

  /// Whether nothing was missing on it, once it's drawn.
  final bool Function()? whole;
}

/// What it's shared as.
enum ShareForm {
  plain('Plain'),
  story('Story', ShareShape.story),
  post('Post', ShareShape.post),
  video('Video');

  const ShareForm(this._label, [this.shape]);

  final String _label;
  String get label => tr(_label);

  /// Of those in a frame.
  final ShareShape? shape;
}

/// Photos of something made on paper, or pages of a digital journal, to send on: as they are,
/// in a frame, or the video of how it was made. What it shows doesn't have to be in the feed.
class SharePage extends ConsumerStatefulWidget {
  const SharePage({
    required this.name,
    required this.items,
    this.first = 0,
    this.chosen = const [],
    this.made,
    this.pack,
    this.onVideo,
    this.aboutVideo = '',
    super.key,
  });

  /// So many slides fit in one post.
  static const most = 10;

  /// Written with each of them.
  final String name;

  /// At least one.
  final List<ShareItem> items;

  /// The one to start with.
  final int first;

  /// All of them to start with, when there are more; at most [most].
  final List<int> chosen;

  /// When: an old album says so under the photo.
  final DateTime? made;

  /// What it's dressed in: the first paper to choose. Null, or the everyday one: the papers
  /// everything can be shared on.
  final WashiPack? pack;

  /// Goes to the video, where there is one, of the item that's seen.
  final void Function(BuildContext context, int index)? onVideo;
  final String aboutVideo;

  @override
  ConsumerState<SharePage> createState() => _SharePageState();
}

class _SharePageState extends ConsumerState<SharePage> {
  /// In the order they were chosen in: that of the slides.
  late List<int> _chosen = widget.chosen.isEmpty ? [widget.first] : widget.chosen;

  /// The one that's seen, of those.
  int _at = 0;
  int _paper = 0;

  /// How often they came back from the whole list: the row starts at the first one again.
  int _picked = 0;
  ShareForm _form = ShareForm.story;

  /// Being made, of [_chosen].
  int? _making;

  final _seen = GlobalKey();
  final _button = GlobalKey();

  bool get _busy => _making != null;

  void _flip(int index) {
    if (_busy) return;
    final there = _chosen.indexOf(index);
    if (there < 0 && _chosen.length >= SharePage.most) {
      return say(context, tr('Up to {count} at once.', {'count': SharePage.most}));
    }
    // One is left: without any there's nothing to share.
    if (there >= 0 && _chosen.length == 1) return;
    setState(() {
      _chosen = there < 0 ? [..._chosen, index] : ([..._chosen]..removeAt(there));
      _at = there < 0 ? _chosen.length - 1 : math.min(_at, _chosen.length - 1);
    });
  }

  void _go(int at) {
    if (_busy || at < 0 || at >= _chosen.length) return;
    setState(() => _at = at);
  }

  Future<void> _all() async {
    final chosen = await Navigator.of(context).push<List<int>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _AllItems(items: widget.items, chosen: _chosen),
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    setState(() {
      _chosen = chosen;
      _at = 0;
      _picked++;
    });
  }

  Future<void> _share() async {
    final files = <SharedFile>[];
    var whole = true;
    try {
      // Each is looked at while it's made: what's shared is what was seen.
      for (var at = 0; at < _chosen.length; at++) {
        setState(() {
          _at = at;
          _making = at;
        });
        final file = await _make(at);
        if (file == null) return;
        files.add(file);
        if (widget.items[_chosen[at]].whole?.call() == false) whole = false;
      }
      if (!mounted) return;
      if (!whole) say(context, tr('Something is missing'));
      final box = _button.currentContext?.findRenderObject() as RenderBox?;
      await ref.read(sharePicturesProvider)(
        files,
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object catch (error, trace) {
      debugPrint('Sharing failed: $error\n$trace');
      if (mounted) say(context, tr('Couldn\'t share the picture. Try again.'));
    } finally {
      if (mounted) setState(() => _making = null);
    }
  }

  /// Null when the page was left meanwhile.
  Future<SharedFile?> _make(int at) async {
    final item = widget.items[_chosen[at]];
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    final picture = item.picture(context);
    Object? missing;
    await precacheImage(picture, context, onError: (error, _) => missing = error);
    // Rather nothing than a frame with nothing in it.
    if (missing case final error?) {
      await picture.evict();
      throw error;
    }
    if (!mounted) return null;
    if (_form == ShareForm.plain) {
      final (:jpeg, width: _, height: _) = await packPage(await _imageOf(picture));
      return (bytes: jpeg, name: item.file ?? 'snailog-${at + 1}.jpg');
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    final boundary = _seen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return (
      bytes: data!.buffer.asUint8List(),
      name: _chosen.length == 1 ? 'snailog.png' : 'snailog-${at + 1}.png',
    );
  }

  Future<ui.Image> _imageOf(ImageProvider picture) {
    final done = Completer<ui.Image>();
    final stream = picture.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!done.isCompleted) done.complete(info.image.clone());
        info.dispose();
        stream.removeListener(listener);
      },
      onError: (error, trace) {
        if (!done.isCompleted) done.completeError(error, trace);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return done.future;
  }

  @override
  Widget build(BuildContext context) {
    final look = ref.watch(shareLookProvider);
    final pack = widget.pack ?? WashiPack.everyday;
    final papers = [if (!pack.isEveryday) (pack.paper, pack.tapes.first.color), ...sharePapers];
    final framed = _form.shape != null;
    final locked = framed && look.pro && !ref.watch(hasEverythingProvider);
    final handle = ref.watch(myProfileProvider).value?.handle;
    final signature = [
      ref.watch(hobbyProvider).appName,
      if (handle != null) '@$handle',
    ].join(' · ');

    Widget slide(int at) {
      final item = widget.items[_chosen[at]];
      final here = at == _at;
      final photo = _Photo(item, sharp: here);
      return switch (_form) {
        ShareForm.plain => SizedBox.fromSize(size: _sizeOf(item), child: photo),
        ShareForm.video => _VideoStill(item: item, photo: photo, signature: signature),
        _ => PackScope(
          pack: pack,
          paper: _paper == 0,
          child: SharedPicture(
            look: look,
            shape: _form.shape!,
            paper: papers[_paper],
            name: widget.name,
            aspectRatio: item.aspectRatio,
            photo: photo,
            made: widget.made,
            signature: signature,
          ),
        ),
      };
    }

    return Scaffold(
      appBar: itemBar(
        context,
        title: tr('Share'),
        trailing: _chosen.length < 2 || _form == ShareForm.video
            ? null
            : Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  tr('{x} of {length}', {'x': _at + 1, 'length': _chosen.length}),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
      ),
      body: StudioLayout(
        roomy: 700,
        preview: _Slides(
          count: _form == ShareForm.video ? 1 : _chosen.length,
          at: _form == ShareForm.video ? 0 : _at,
          sizeOf: (at) => _sizeOf(widget.items[_chosen[_form == ShareForm.video ? _at : at]]),
          keyOf: (at) => ValueKey(_chosen[_form == ShareForm.video ? _at : at]),
          seen: _seen,
          onGo: _go,
          builder: (at) => slide(_form == ShareForm.video ? _at : at),
        ),
        tools: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (widget.items.length > 1)
                _Row(
                  key: ValueKey(_picked),
                  items: widget.items,
                  chosen: _chosen,
                  onFlip: _flip,
                  onAll: _all,
                ),
              _Forms(
                form: _form,
                video: widget.onVideo != null,
                onForm: _busy ? (_) {} : (form) => setState(() => _form = form),
              ),
              // What's below doesn't move when another is chosen.
              Stack(
                alignment: Alignment.center,
                children: [
                  Visibility(
                    visible: framed,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: IgnorePointer(
                      ignoring: _busy,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          ShareLooks(sample: Builder(builder: widget.items[_chosen[_at]].thumb)),
                          Visibility(
                            visible: look.onPaper,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: SharePapers(
                              pack: pack.isEveryday ? null : pack,
                              paper: _paper,
                              onPaper: (paper) => setState(() => _paper = paper),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!framed)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        _form == ShareForm.video
                            ? widget.aboutVideo
                            : tr('As it is, without a frame or words.'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                ],
              ),
              if (_form == ShareForm.video)
                FilledButton.icon(
                  onPressed: () => widget.onVideo!(context, _chosen[_at]),
                  icon: const Icon(Icons.movie_creation_outlined),
                  label: Text(tr('Make the video')),
                )
              else if (locked) ...[
                FilledButton(
                  onPressed: () => context.push(Routes.pro),
                  child: Text(tr('Share it with PRO')),
                ),
                TextButton(
                  onPressed: () => ref.read(shareLookProvider.notifier).choose(ShareLook.washi),
                  child: Text(tr('Use Washi instead')),
                ),
              ] else
                FilledButton.icon(
                  key: _button,
                  onPressed: _busy ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text(switch (_making) {
                    final at? when _chosen.length > 1 => tr('Making picture {x} of {count}…', {
                      'x': at + 1,
                      'count': _chosen.length,
                    }),
                    _? => tr('Making the picture…'),
                    null when _chosen.length > 1 => tr('Share {count} pictures', {
                      'count': _chosen.length,
                    }),
                    null => tr('Share'),
                  }),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Size _sizeOf(ShareItem item) => switch (_form) {
    ShareForm.plain => Size(360, 360 / item.aspectRatio.clamp(0.3, 3)),
    ShareForm.video => ShareShape.story.size,
    _ => _form.shape!.size,
  };
}

/// The slides beside each other, the one at [at] in the middle and the next one looking round
/// the corner.
class _Slides extends StatelessWidget {
  const _Slides({
    required this.count,
    required this.at,
    required this.sizeOf,
    required this.keyOf,
    required this.seen,
    required this.onGo,
    required this.builder,
  });

  final int count;
  final int at;

  /// How large the slide is; it's shown as large as fits.
  final Size Function(int at) sizeOf;
  final Key Function(int at) keyOf;

  /// Around the picture that's shared.
  final GlobalKey seen;
  final ValueChanged<int> onGo;
  final Widget Function(int at) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const between = 14.0;
      final room = Size(
        math.max(40, box.maxWidth - (count > 1 ? 88 : 40)),
        math.max(40, box.maxHeight - 28),
      );
      Size fitted(int at) => applyBoxFit(BoxFit.contain, sizeOf(at), room).destination;
      final (middle, own) = (box.maxWidth / 2, fitted(at));
      double left(int one) => switch (one - at) {
        0 => middle - own.width / 2,
        < 0 => middle - own.width / 2 - between - fitted(one).width,
        _ => middle + own.width / 2 + between,
      };
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: count < 2
            ? null
            : (drag) {
                final speed = drag.primaryVelocity ?? 0;
                if (speed.abs() > 80) onGo(at + (speed < 0 ? 1 : -1));
              },
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            const SizedBox.expand(),
            for (var one = math.max(0, at - 1); one <= math.min(count - 1, at + 1); one++)
              AnimatedPositioned(
                key: keyOf(one),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: left(one),
                top: 10 + (room.height - fitted(one).height) / 2,
                width: fitted(one).width,
                height: fitted(one).height,
                child: GestureDetector(
                  onTap: one == at ? null : () => onGo(one),
                  child: AnimatedOpacity(
                    opacity: one == at ? 1 : 0.5,
                    duration: const Duration(milliseconds: 220),
                    child: DecoratedBox(
                      decoration: const BoxDecoration(boxShadow: paperShadow),
                      child: FittedBox(
                        child: RepaintBoundary(
                          key: one == at ? seen : null,
                          child: ClipRect(
                            child: SizedBox.fromSize(size: sizeOf(one), child: builder(one)),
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
    },
  );
}

/// [item] over a smaller one that's there sooner; only that, when it's beside the one that's
/// seen: as [sharp] as it's shared it takes a lot of memory.
class _Photo extends StatelessWidget {
  const _Photo(this.item, {required this.sharp});

  final ShareItem item;
  final bool sharp;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: AppTheme.sand),
      item.thumb(context),
      if (sharp)
        Image(
          image: item.picture(context),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
    ],
  );
}

/// What stands for the video, before it's made.
class _VideoStill extends StatelessWidget {
  const _VideoStill({required this.item, required this.photo, required this.signature});

  final ShareItem item;
  final Widget photo;
  final String signature;

  @override
  Widget build(BuildContext context) {
    final ratio = item.aspectRatio.clamp(0.5, 1.8);
    final wide = math.min(290.0, 430 * ratio);
    return ColoredBox(
      color: AppTheme.ink,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: wide,
            height: wide / ratio,
            padding: const EdgeInsets.all(8),
            color: AppTheme.print,
            child: photo,
          ),
          CircleAvatar(
            radius: 46,
            backgroundColor: Theme.of(context).colorScheme.tertiary,
            child: const Icon(Icons.play_arrow_rounded, size: 60, color: AppTheme.ink),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: LookSignature(signature, ink: AppTheme.print),
          ),
        ],
      ),
    );
  }
}

/// All there is to choose from in a row, however many, with the way to see them all.
class _Row extends StatefulWidget {
  const _Row({
    required this.items,
    required this.chosen,
    required this.onFlip,
    required this.onAll,
    super.key,
  });

  final List<ShareItem> items;
  final List<int> chosen;
  final ValueChanged<int> onFlip;
  final VoidCallback onAll;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  static const _step = 64.0;

  ScrollController? _scroll;

  /// The first one that's chosen is in sight, with one before it.
  ScrollController _scrollIn(double width) => _scroll ??= ScrollController(
    initialScrollOffset: math.max(
      0,
      math.min((widget.chosen.first - 1) * _step, widget.items.length * _step - width),
    ),
  );

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 76,
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => ListView.builder(
                controller: _scrollIn(box.maxWidth),
                scrollDirection: Axis.horizontal,
                itemExtent: _step,
                itemCount: widget.items.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _Pickable(
                    widget.items[index],
                    number: widget.chosen.indexOf(index) + 1,
                    onTap: () => widget.onFlip(index),
                  ),
                ),
              ),
            ),
          ),
          if (widget.items.length > 4) ...[
            const SizedBox(width: 6),
            Semantics(
              button: true,
              label: '${tr('All')} ${widget.items.length}',
              excludeSemantics: true,
              onTap: widget.onAll,
              child: Material(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(13),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: widget.onAll,
                  child: SizedBox(
                    width: 56,
                    height: 66,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${tr('All')}\n${widget.items.length}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One to choose, with its [number] among the slides; 0 when it isn't one of them.
class _Pickable extends StatelessWidget {
  const _Pickable(this.item, {required this.number, required this.onTap});

  final ShareItem item;
  final int number;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final on = number > 0;
    return Semantics(
      button: true,
      selected: on,
      label: item.label,
      value: on ? '$number' : null,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 5, 4, 5),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: on ? colors.primary : colors.outlineVariant,
                    width: on ? 3 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: item.thumb(context),
                ),
              ),
            ),
            if (on)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
                  child: Text(
                    '$number',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: colors.onPrimary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// As it is, in a frame of one of two shapes, or as a video.
class _Forms extends StatelessWidget {
  const _Forms({required this.form, required this.video, required this.onForm});

  final ShareForm form;
  final bool video;
  final ValueChanged<ShareForm> onForm;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest,
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          spacing: 4,
          children: [
            for (final one in ShareForm.values)
              if (video || one != ShareForm.video)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: one == form,
                    child: Material(
                      color: one == form ? colors.primary : Colors.transparent,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onForm(one),
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              one.label,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: one == form ? colors.onPrimary : colors.onSurface,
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
      ),
    );
  }
}

/// All of them, a part at a time: a journal can have hundreds of pages.
class _AllItems extends StatefulWidget {
  const _AllItems({required this.items, required this.chosen});

  final List<ShareItem> items;
  final List<int> chosen;

  @override
  State<_AllItems> createState() => _AllItemsState();
}

class _AllItemsState extends State<_AllItems> {
  static const _each = 60;
  static const _widest = 110.0;
  static const _between = 8.0;
  static const _shape = 0.76;

  late List<int> _chosen = widget.chosen;

  /// Which part is seen; null for those that are chosen.
  late int? _part = widget.chosen.first ~/ _each;

  /// Those seen under 'Chosen' stay there when they're tapped off.
  List<int> _were = const [];

  final _here = GlobalKey();

  ScrollController? _scroll;

  /// Of the part they came to: the one that's chosen is in sight, with a row above it.
  ScrollController _scrollIn(Size room) {
    if (_scroll case final there?) return there;
    final wide = room.width - 28;
    final columns = (wide / (_widest + _between)).ceil();
    final row = (wide - _between * (columns - 1)) / columns / _shape + _between;
    final items = math.min(_each, widget.items.length - _part! * _each);
    return _scroll = ScrollController(
      initialScrollOffset: math.max(
        0,
        math.min(
          (widget.chosen.first % _each ~/ columns - 1) * row,
          (items / columns).ceil() * row + 24 - _between - room.height,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Page 200 is in the fourth part, which can be beyond the edge.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_here.currentContext case final here?) {
        unawaited(Scrollable.ensureVisible(here, alignment: 0.5));
      }
    });
  }

  void _flip(int index) {
    final there = _chosen.contains(index);
    // It says so already, above the button.
    if (!there && _chosen.length >= SharePage.most) return;
    setState(() {
      _chosen = there
          ? [
              for (final one in _chosen)
                if (one != index) one,
            ]
          : [..._chosen, index];
    });
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.items.length;
    final from = (_part ?? 0) * _each;
    final shown = _part == null
        ? _were
        : [for (var i = from; i < math.min(count, from + _each); i++) i];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Which ones?'))),
      body: Column(
        children: [
          if (count > _each || _chosen.length > 1)
            SizedBox(
              height: 52,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final part in [null, for (var i = 0; i * _each < count; i++) i])
                      Padding(
                        key: part == _part ? _here : null,
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          showCheckmark: false,
                          label: Text(
                            part == null
                                ? '${tr('Chosen')} · ${_chosen.length}'
                                : '${part * _each + 1}–${math.min(count, (part + 1) * _each)}',
                          ),
                          selected: part == _part,
                          onSelected: (_) => setState(() {
                            _part = part;
                            _were = _chosen;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => GridView.builder(
                key: ValueKey(_part),
                controller: _part == widget.chosen.first ~/ _each ? _scrollIn(box.biggest) : null,
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: _widest,
                  childAspectRatio: _shape,
                  crossAxisSpacing: _between,
                  mainAxisSpacing: _between,
                ),
                itemCount: shown.length,
                itemBuilder: (context, at) => _Pickable(
                  widget.items[shown[at]],
                  number: _chosen.indexOf(shown[at]) + 1,
                  onTap: () => _flip(shown[at]),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Text(
                  tr('Up to {count} at once.', {'count': SharePage.most}),
                  textAlign: TextAlign.center,
                  style: _chosen.length < SharePage.most
                      ? null
                      : const TextStyle(fontWeight: FontWeight.w800),
                ),
                FilledButton(
                  onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, _chosen),
                  child: Text(tr('Use {count}', {'count': _chosen.length})),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
