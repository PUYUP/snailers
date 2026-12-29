import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart' show getTemporaryDirectory;
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../i18n/tr.dart';
import '../../core/network/api_providers.dart' show snailogApiProvider;
import '../../routing/router.dart' show Routes;
import '../../ui/brand.dart' show Brand;
import '../../ui/say.dart';
import '../pro/pro_status.dart' show hasEverythingProvider;
import 'film.dart';
import 'recording_player.dart' show Playable;
import 'shelf.dart';

/// Hands a film to the phone's own share sheet: Instagram, TikTok, WhatsApp, or saving it.
final shareFilmProvider = Provider<Future<void> Function(File film, Rect? from)>(
  (_) =>
      (film, from) => SharePlus.instance.share(
        ShareParams(
          files: [XFile(film.path, mimeType: 'video/mp4')],
          fileNameOverrides: const ['snailog.mp4'],
          sharePositionOrigin: from,
        ),
      ),
);

/// How a page of one's own was made, as a video: seen as it will be, made on the phone, and
/// shared.
class FilmPage extends ConsumerStatefulWidget {
  const FilmPage(this.shelf, this.page, {super.key});

  final Shelf shelf;
  final String page;

  static Future<void> open(BuildContext context, Shelf shelf, String page) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => FilmPage(shelf, page)));

  @override
  ConsumerState<FilmPage> createState() => _FilmPageState();
}

class _FilmPageState extends ConsumerState<FilmPage> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this);
  final _logo = GlobalKey();
  final _button = GlobalKey();
  Playable? _playable;
  Film? _film;
  ui.Image? _drawnLogo;
  List<Duration> _lengths = const [];
  Object? _wrong;
  bool _nothing = false;

  /// How far it is, while it's being made.
  double? _part;
  bool _stop = false;

  /// Made as it's chosen now, and whether that was with the logo.
  File? _made;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _wrong = null);
    try {
      final found = await Playable.own(
        widget.shelf,
        ref.read(snailogApiProvider).journal,
        widget.page,
      );
      if (!mounted) return found?.dispose();
      if (found == null) return setState(() => _nothing = true);
      // The logo is a picture of what's on the screen by now.
      final logo = _logo.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final drawn = await logo.toImage(pixelRatio: 4);
      if (!mounted) {
        found.dispose();
        return drawn.dispose();
      }
      _drawnLogo = drawn;
      _playable = found;
      _lengths = Film.lengthsOf(found);
      _choose(_lengths.first);
    } on Object catch (error) {
      if (mounted) setState(() => _wrong = error);
    }
  }

  void _choose(Duration length) {
    final old = _film;
    setState(() {
      _made = null;
      _film = Film(
        _playable!,
        length: length,
        logo: ref.read(hasEverythingProvider) ? null : _drawnLogo,
      );
    });
    // It may still be on the screen until the next one is.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    _time.duration = length;
    unawaited(_time.repeat());
  }

  Future<void> _make() async {
    final chosen = _film!;
    // Of its own, so what's on the screen isn't drawn from the same things.
    final film = Film(_playable!, length: chosen.length, logo: chosen.logo);
    _time.stop();
    setState(() {
      _part = 0;
      _stop = false;
    });
    _awake(true);
    try {
      final file = File('${(await getTemporaryDirectory()).path}/snailog_film.mp4');
      final done = await film.make(
        file,
        onDone: (part) {
          if (!mounted || _stop) return false;
          setState(() => _part = part);
          return true;
        },
      );
      if (!mounted) return;
      if (done) {
        _made = file;
        await _share();
      }
    } on Object catch (error) {
      debugPrint('journal: no film: $error');
      if (mounted) say(context, tr('The video couldn’t be made. Try again.'));
    } finally {
      _awake(false);
      film.dispose();
      if (mounted) {
        setState(() => _part = null);
        unawaited(_time.repeat());
      } else {
        // It was waited for before letting go of what it's drawn from.
        _letGo();
      }
    }
  }

  /// A phone that goes to sleep stops making it.
  void _awake(bool on) => unawaited(WakelockPlus.toggle(enable: on).catchError((Object _) {}));

  Future<void> _share() async {
    final box = _button.currentContext?.findRenderObject() as RenderBox?;
    try {
      await ref.read(shareFilmProvider)(
        _made!,
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object catch (error) {
      debugPrint('journal: film not shared: $error');
      if (!mounted) return;
      say(context, tr('That didn’t work. Try again in a moment.'));
      // The phone can have cleared it away.
      if (!_made!.existsSync()) setState(() => _made = null);
    }
  }

  void _letGo() {
    _playable?.dispose();
    _drawnLogo?.dispose();
  }

  @override
  void dispose() {
    _time.dispose();
    _film?.dispose();
    if (_part == null) _letGo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final everything = ref.watch(hasEverythingProvider);
    // Bought just now: the logo goes.
    ref.listen(hasEverythingProvider, (_, _) {
      if (_film case final film? when _part == null) _choose(film.length);
    });
    final film = _film;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Video of this page'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Painted, but out of sight below the video.
                  Center(
                    child: RepaintBoundary(
                      key: _logo,
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Brand('snailog', size: 26),
                      ),
                    ),
                  ),
                  ColoredBox(
                    color: theme.scaffoldBackgroundColor,
                    child: _nothing || _wrong != null
                        ? _instead(theme)
                        : film == null
                        ? const Center(child: CircularProgressIndicator())
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: Film.size.aspectRatio,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(20),
                                  child: RepaintBoundary(
                                    child: CustomPaint(painter: _FilmPainter(film, _time)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            if (film != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: _part == null
                    ? _choices(theme, film, everything: everything)
                    : _progress(theme),
              ),
          ],
        ),
      ),
    );
  }

  Widget _instead(ThemeData theme) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(
            _nothing
                ? tr(
                    'Nothing was recorded here yet. Work on this page, and you can watch it after.',
                  )
                : tr('That can’t be played now. Try again later.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
          if (!_nothing) OutlinedButton(onPressed: _load, child: Text(tr('Try again'))),
        ],
      ),
    ),
  );

  Widget _choices(ThemeData theme, Film film, {required bool everything}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      if (_lengths.length > 1)
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          children: [
            for (final length in _lengths)
              ChoiceChip(
                label: Text(tr('{seconds} seconds', {'seconds': length.inSeconds})),
                showCheckmark: false,
                selected: length == film.length,
                onSelected: (_) => _choose(length),
              ),
          ],
        ),
      FilledButton.icon(
        key: _button,
        onPressed: _made == null ? _make : _share,
        icon: Icon(_made == null ? Icons.movie_creation_outlined : Icons.ios_share_rounded),
        label: Text(_made == null ? tr('Make the video') : tr('Share')),
      ),
      if (!everything)
        TextButton(
          onPressed: () => context.push(Routes.pro),
          child: Text(tr('Without the snailog logo? That’s in PRO.'), textAlign: TextAlign.center),
        ),
    ],
  );

  Widget _progress(ThemeData theme) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      Text(
        tr('Making the video… {percent}%', {'percent': (_part! * 100).round()}),
        textAlign: TextAlign.center,
        style: theme.textTheme.titleMedium,
      ),
      LinearProgressIndicator(value: _part, minHeight: 8, borderRadius: BorderRadius.circular(4)),
      Text(
        tr('Keep snailog open until it’s done.'),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge,
      ),
      TextButton(onPressed: () => _stop = true, child: Text(tr('Cancel'))),
    ],
  );
}

class _FilmPainter extends CustomPainter {
  _FilmPainter(this.film, this.time) : super(repaint: time);

  final Film film;
  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / Film.size.width);
    film.paint(canvas, time.value);
  }

  @override
  bool shouldRepaint(_FilmPainter old) => old.film != film;
}
