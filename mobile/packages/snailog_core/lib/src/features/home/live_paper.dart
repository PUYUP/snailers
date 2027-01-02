import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show LiveSession, Replay, VisibilityEnum;

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/packs/pack.dart';
import '../../ui/washi.dart';
import '../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../live/presentation/live_card.dart' show LivePill, LiveSlides;
import '../live/presentation/live_tab.dart' show duration;
import '../../i18n/tr.dart';
import '../../ui/net_picture.dart';

TextStyle? _name(BuildContext context) =>
    Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.ink);

TextStyle? _small(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.ink.withValues(alpha: 0.76));

/// Who is live now, on top of Home: what the app is about, before anything else. More than
/// one are pages to swipe through; mine is the first.
class LiveNowPaper extends StatefulWidget {
  const LiveNowPaper({required this.sessions, required this.onOpen, super.key});

  /// At least one.
  final List<LiveSession> sessions;
  final ValueChanged<String> onOpen;

  @override
  State<LiveNowPaper> createState() => _LiveNowPaperState();
}

class _LiveNowPaperState extends State<LiveNowPaper> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _open(LiveSession session) => widget.onOpen(Routes.liveSession(session.id));

  /// Only mine can be: nobody else has it here.
  static bool _isPrivate(LiveSession session) => session.visibility == VisibilityEnum.private;

  static String _who(LiveSession session) => session.mine ? tr('You’re live') : session.author.name;

  @override
  Widget build(BuildContext context) {
    final sessions = widget.sessions;
    final current = sessions[math.min(_page, sessions.length - 1)];
    final scaler = MediaQuery.textScalerOf(context);
    final words = scaler.scale(20) * 1.45 + scaler.scale(16) * 1.6;
    return TapedPaper(
      key: const Key('live-now'),
      color: AppTheme.rose,
      tape: const Color(0xFFF2937E),
      pattern: WashiPattern.hearts,
      tapeAt: const Alignment(0.75, 0),
      tilt: 0.5,
      label: _isPrivate(current)
          ? '${current.name}. ${_who(current)}, ${tr('private')}'
          : tr('{name}, live. {who}, {watching} watching', {
              'name': current.name,
              'who': _who(current),
              'watching': current.watching,
            }),
      holdsButton: true,
      onTap: () => _open(current),
      child: Column(
        children: [
          SizedBox(
            height: 214 + math.max(48.0, words),
            child: PageView.builder(
              controller: _pages,
              itemCount: sessions.length,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (context, index) => _session(context, sessions[index]),
            ),
          ),
          if (sessions.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 6,
                  children: [
                    for (var i = 0; i < sessions.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: i == _page ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: AppTheme.ink.withValues(alpha: i == _page ? 1 : 0.3),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _session(BuildContext context, LiveSession session) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 14, 0),
    child: Column(
      children: [
        ExcludeSemantics(
          child: SizedBox(
            height: 178,
            width: double.infinity,
            child: Stack(
              children: [
                Positioned.fill(child: _Prints(session: session)),
                LivePill(took: duration(DateTime.now().difference(session.startedAt))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        session.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _name(context),
                      ),
                      const SizedBox(height: 2),
                      _By(
                        name: session.author.name,
                        avatar: session.author.avatar,
                        words: [
                          _who(session),
                          if (_isPrivate(session))
                            tr('private')
                          else if (session.watching > 0)
                            tr('{watching} watching', {'watching': session.watching}),
                        ].join(', '),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(88, 46)),
                onPressed: () => _open(session),
                child: Text(session.mine ? tr('Continue') : tr('Watch')),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A small face and a line of words.
class _By extends StatelessWidget {
  const _By({required this.name, required this.avatar, required this.words});

  final String name;
  final String? avatar;
  final String words;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Theme(
        data: AppTheme.onPaper(context),
        child: AuthorAvatar(name: name, url: avatar, size: 24),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(words, maxLines: 1, overflow: TextOverflow.ellipsis, style: _small(context)),
      ),
    ],
  );
}

/// The latest photos of a session as prints on top of each other, the newest in front.
class _Prints extends StatelessWidget {
  const _Prints({required this.session});

  final LiveSession session;

  @override
  Widget build(BuildContext context) {
    final photos = session.photos.length <= 3
        ? session.photos
        : session.photos.sublist(session.photos.length - 3);
    if (photos.isEmpty) return _words(context);
    return LayoutBuilder(
      builder: (context, box) {
        const width = 146.0;
        const height = 160.0;
        // One print lies in the middle; more spread over the width.
        final step = photos.length < 2 ? 0.0 : (box.maxWidth - width - 8) / (photos.length - 1);
        final left = photos.length < 2 ? (box.maxWidth - width) / 2 : 4.0;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (index, url) in photos.indexed)
              Positioned(
                left: left + step * index,
                top: index == photos.length - 1 ? 12 : const [10.0, 2.0][index % 2],
                child: Transform.rotate(
                  angle: index == photos.length - 1 ? 0.07 : const [-0.1, 0.03][index % 2],
                  child: Container(
                    width: width,
                    height: height,
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(5),
                      boxShadow: paperShadow,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: ColoredBox(
                        color: AppTheme.sand,
                        child: Image(
                          image: pictureAt(context, url),
                          fit: BoxFit.cover,
                          width: double.infinity,
                          height: double.infinity,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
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

  /// No photo yet: what the maker is doing, on a page still empty.
  Widget _words(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: ColoredBox(
      color: const Color(0xFFFFFDF8),
      child: CustomPaint(
        painter: const PaperPrintPainter(PaperPrint.grid),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 38, 20, 16),
            child: Text(
              session.status.isEmpty ? tr('A page is about to begin') : '“${session.status}”',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTheme.handwritten(fontSize: 30, color: AppTheme.ink),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Nobody is live: one that just ended and wasn't watched here, its photos played fast.
class ReplayPaper extends StatefulWidget {
  const ReplayPaper({required this.replay, required this.onOpen, super.key});

  final Replay replay;
  final ValueChanged<String> onOpen;

  @override
  State<ReplayPaper> createState() => _ReplayPaperState();
}

class _ReplayPaperState extends State<ReplayPaper> {
  static const _each = Duration(milliseconds: 900);

  /// The finished page stays for this many turns.
  static const _rest = 3;

  Timer? _clock;
  int _turn = 0;
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_clock == null) unawaited(_prepare());
  }

  @override
  void didUpdateWidget(ReplayPaper old) {
    super.didUpdateWidget(old);
    if (old.replay.id == widget.replay.id) return;
    _turn = 0;
    _ready = false;
    unawaited(_prepare());
  }

  /// Plays once every photo is there, so none is a blank.
  Future<void> _prepare() async {
    final id = widget.replay.id;
    _clock ??= Timer.periodic(_each, (_) {
      if (_ready && TickerMode.valuesOf(context).enabled) setState(() => _turn++);
    });
    await Future.wait([
      for (final url in widget.replay.photos)
        precacheImage(pictureAt(context, url), context, onError: (_, _) {}),
    ]);
    if (mounted && id == widget.replay.id) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final replay = widget.replay;
    final last = replay.photos.length - 1;
    final still = MediaQuery.disableAnimationsOf(context);
    final current = still || !_ready
        ? last
        : math.min(_turn % (replay.photos.length + _rest), last);
    final by = tr('{name} by {name2}, {duration}', {
      'name': replay.name,
      'name2': replay.author.name,
      'duration': duration(Duration(minutes: replay.minutes)),
    });
    return PackScope(
      pack: WashiPack.of(replay.pack),
      child: TapedPaper(
        key: const Key('replay'),
        color: const Color(0xFFD6DCF5),
        tape: const Color(0xFFF5B63F),
        pattern: WashiPattern.zigzag,
        tapeAt: const Alignment(-0.75, 0),
        tilt: 0.5,
        label: tr('Watch how it came together: {by}', {'by': by}),
        onTap: () => widget.onOpen(Routes.liveSession(replay.id)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 3 / 2,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      LiveSlides(
                        photos: replay.photos,
                        current: current,
                        fade: const Duration(milliseconds: 260),
                      ),
                      if (!still)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: _Progress(
                            value: _ready ? (current + 1) / replay.photos.length : 0,
                            time: current == 0 ? Duration.zero : _each,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr('Watch how it came together'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.handwritten(fontSize: 28, color: AppTheme.ink),
              ),
              const SizedBox(height: 4),
              _By(name: replay.author.name, avatar: replay.author.avatar, words: by),
            ],
          ),
        ),
      ),
    );
  }
}

/// How far the time-lapse is, on the photo.
class _Progress extends StatelessWidget {
  const _Progress({required this.value, required this.time});

  final double value;
  final Duration time;

  @override
  Widget build(BuildContext context) => Container(
    height: 6,
    alignment: Alignment.centerLeft,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.75),
      borderRadius: BorderRadius.circular(3),
    ),
    child: AnimatedFractionallySizedBox(
      duration: time,
      alignment: Alignment.centerLeft,
      widthFactor: value,
      heightFactor: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.tertiary,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    ),
  );
}
