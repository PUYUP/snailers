import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import '../../../ui/limits.dart';
import '../../../ui/say.dart';
import '../../../ui/stickers.dart';
import '../../../ui/unfinished.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../feed/application/feed_providers.dart' show activityProvider, feedItemProvider;
import '../../kept/kept_collection.dart';
import '../../notifications/application/notifications_providers.dart';
import '../../people/door.dart';
import '../../people/guests.dart';
import '../../sound/record_button.dart';
import '../../sound/sound_panel.dart';
import '../../sound/sound_piece.dart';
import '../../sound/sound_recorder.dart';
import '../../video/video_controls.dart';
import '../../video/video_recorder.dart';
import '../../sound/sound_saved_page.dart';
import '../../sound/sounds.dart';
import '../application/lasted.dart';
import '../application/live_outbox.dart';
import '../application/live_providers.dart';
import '../application/watched.dart';
import '../application/live_socket.dart';
import '../application/live_waiting.dart';
import 'end_live_sheet.dart';
import 'finishing.dart';
import 'live_maker.dart';
import 'live_moments.dart';
import 'live_settings.dart';
import 'live_stage.dart';
import 'creation_viewer.dart';
import 'stage_layout.dart';
import '../../../ui/packs/pack.dart';
import '../../../i18n/tr.dart';

/// A live session on one screen, without scrolling: a stage filling the top with
/// controls floating on it, what the maker is doing now, and a timeline that slides
/// sideways. Watchers follow along over a WebSocket; the maker's stage is a canvas
/// (text, an interval camera, materials). Ended, it's the page of the creation made.
class LiveSessionPage extends ConsumerStatefulWidget {
  const LiveSessionPage({required this.sessionId, this.momentId, super.key});

  final String sessionId;

  /// The moment a watcher starts at (a use of a material is one too); the newest without one.
  final String? momentId;

  @override
  ConsumerState<LiveSessionPage> createState() => _LiveSessionPageState();
}

class _LiveSessionPageState extends ConsumerState<LiveSessionPage> {
  /// The socket brings changes at once; without one they're asked for. With one only now
  /// and then, in case it missed something.
  static const _fallbackEvery = Duration(seconds: 30);
  static const _withSocketEvery = 4;
  Timer? _poll;
  Timer? _clock;
  int _turns = 0;

  /// Since when another app is on the screen: nothing is asked for meanwhile.
  DateTime? _hidden;
  late final _seen = AppLifecycleListener(onHide: () => _hidden = DateTime.now(), onShow: _back);

  bool get _live {
    final session = ref.read(liveSessionProvider(widget.sessionId));
    return !_shut(session) && (session.value?.isLive ?? false);
  }

  /// Not for who's watching any more: it was called off, or became private. What they saw last
  /// goes with it. Whoever makes it keeps their page, whatever the server says.
  static bool _shut(AsyncValue<LiveSessionDetail> session) =>
      !(session.value?.mine ?? false) &&
      switch (session.error) {
        final error? => isGone(error),
        null => false,
      };

  @override
  void initState() {
    super.initState();
    _seen;
    _poll = Timer.periodic(_fallbackEvery, (_) {
      if (_hidden != null || !_live) return;
      final heard = ref.read(liveSocketProvider(widget.sessionId).notifier).isOpen;
      if (heard && ++_turns % _withSocketEvery != 0) return;
      ref.invalidate(liveSessionProvider(widget.sessionId));
    });
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
    // Not while the page is being built.
    Future.microtask(() {
      if (mounted) ref.read(watchedLivesProvider.notifier).saw(widget.sessionId);
    });
  }

  /// On the screen again: what happened meanwhile, over a new socket when the phone has
  /// probably dropped the old one.
  void _back() {
    final since = _hidden;
    _hidden = null;
    if (since == null || !_live) return;
    ref.invalidate(liveSessionProvider(widget.sessionId));
    if (DateTime.now().difference(since) > const Duration(seconds: 20)) {
      ref.invalidate(liveSocketProvider(widget.sessionId));
    }
  }

  // Its sound is recorded as long as this page is there: whoever leaves it stops it, and
  // begins again themselves.
  late final SoundRecorder _recorder = ref.read(soundRecorderProvider.notifier);
  // So is its video.
  late final VideoRecorder _video = ref.read(videoRecorderProvider.notifier);
  late ScaffoldMessengerState _messenger;
  late NavigatorState _navigator;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _recorder;
    _video;
    _messenger = ScaffoldMessenger.of(context);
    _navigator = Navigator.of(context, rootNavigator: true);
  }

  void _stopVideo() {
    if (_video.of != aboutLive(widget.sessionId)) return;
    final (video, messenger) = (_video, _messenger);
    scheduleMicrotask(() async {
      if ((await video.stop()).isEmpty) return;
      messenger.showSnackBar(SnackBar(content: Text(tr('Your video is kept on this phone.'))));
    });
  }

  void _stopSound() {
    if (_recorder.of != aboutLive(widget.sessionId)) return;
    final (recorder, messenger, navigator) = (_recorder, _messenger, _navigator);
    scheduleMicrotask(() async {
      final heard = await recorder.stop();
      SoundPanel.tellKept(messenger, navigator, heard, comes: recorder.comes);
    });
  }

  @override
  void dispose() {
    _stopVideo();
    _stopSound();
    _seen.dispose();
    _poll?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(liveSessionProvider(widget.sessionId));
    // The lists and notices it was in know nothing of that yet.
    ref.listen(liveSessionProvider(widget.sessionId), (before, now) {
      if (!_shut(now) || (before != null && _shut(before))) return;
      ref
        ..invalidate(liveListProvider)
        ..invalidate(activityProvider);
      ref.read(notificationsActionsProvider).refresh();
    });
    if (_shut(session)) {
      return DoorPage(
        id: widget.sessionId,
        gone: const _Shut(),
        onOpen: (_) => ref.invalidate(liveSessionProvider(widget.sessionId)),
      );
    }
    final live = session.value?.isLive ?? false;
    // Open the socket only while it's live; the count comes from it, or the last load.
    final watching = live ? ref.watch(liveSocketProvider(widget.sessionId)) : null;
    // Published, it's also a creation: what it says, and what people do with it.
    final finished = session.value?.finished ?? false;
    final card = finished ? ref.watch(feedItemProvider(session.value!.creationId)).value : null;
    final page = switch (session) {
      // Also while it's read again, or can't be: no connection never ends the making.
      AsyncValue(:final value?) when value.mine && value.isLive => _MakerView(
        session: ref.asItIs(value),
        watching: watching ?? value.watching,
      ),
      AsyncValue(:final value?) => Scaffold(
        body: PackGround(
          child: CreationViewer(
            session: ref.asItIs(value),
            watching: watching ?? value.watching,
            momentId: widget.momentId,
            card: card,
          ),
        ),
      ),
      _ => Scaffold(
        appBar: AppBar(),
        body: AsyncSection(
          value: session,
          onRetry: () => ref.invalidate(liveSessionProvider(widget.sessionId)),
          builder: (_) => const SizedBox.shrink(),
        ),
      ),
    };
    // The stage is the photos'; the pack is what's around it.
    return Dressed(pack: WashiPack.of(session.value?.pack ?? ''), child: page);
  }
}

class _Shut extends StatelessWidget {
  const _Shut();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: Center(
      child: QuietMessage(
        title: tr('Not here anymore'),
        body: tr('The live ended without being shared, was made private, or you hid it.'),
      ),
    ),
  );
}

// -------------------------------------------------------------------------- making ----

class _MakerView extends ConsumerStatefulWidget {
  const _MakerView({required this.session, required this.watching});

  final LiveSessionDetail session;
  final int watching;

  @override
  ConsumerState<_MakerView> createState() => _MakerViewState();
}

class _MakerViewState extends ConsumerState<_MakerView> with KeepsUnfinished<_MakerView> {
  /// The least room left under the stage: the last-action bar, the status, a short
  /// timeline, and the gaps between.
  static double _belowAtLeast(BuildContext context) =>
      52 + 10 + NowCard.height(context) + 10 + TimelineCard.bareAtLeast(context) + 22;

  MakerMode _mode = MakerMode.camera;
  bool _busy = false;

  /// It's over, and the rest is on its way.
  Finishing? _finishing;
  bool _canLeave = false;

  /// Whoever leaves meanwhile doesn't wait for that: from then on it goes by itself, also when
  /// the app is closed.
  Completer<void>? _later;
  late final _hides = AppLifecycleListener(onHide: _leave);
  void _leave() {
    if (_later case final later? when !later.isCompleted) later.complete();
  }

  /// The note being written: still there after a look at the camera.
  final _note = TextEditingController();

  LiveSessionDetail get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _hides;
    unawaited(ref.read(videoRecorderProvider.notifier).tidy());
    // Posted behind another app: it doesn't come back to be posted again.
    _note.addListener(() {
      if (_note.text.isEmpty) keepAgain();
    });
  }

  @override
  String get form => 'note ${_session.id}';

  @override
  Map<String, Object?>? get filledIn =>
      _note.text.trim().isEmpty ? null : {'note': _note.text, 'open': _mode == MakerMode.text};

  @override
  bool fillIn(Map<String, Object?> filled) {
    _note.text = filled['note']! as String;
    if (filled['open'] == true) _mode = MakerMode.text;
    return false; // they see it
  }

  @override
  void dispose() {
    _leave();
    _hides.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<bool> _do(Future<void> Function(LiveActions actions) action) async {
    if (_busy) return false;
    setState(() => _busy = true);
    final done = await runAction(context, () => action(ref.read(liveActionsProvider)));
    if (mounted) setState(() => _busy = false);
    return done;
  }

  Future<void> _status() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(
        title: tr('What are you doing?'),
        initial: _session.status,
        hint: tr('Gluing washi'),
      ),
    );
    if (text != null) await _do((a) => a.setStatus(_session.id, text));
  }

  Future<void> _end() async {
    final choice = await showModalBottomSheet<({bool publish, VisibilityEnum visibility})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => EndLiveSheet(session: _session),
    );
    if (choice == null || !mounted) return;
    await _finish(publish: choice.publish, visibility: choice.visibility);
  }

  /// It's over: from here on nothing is recorded, whatever still has to be sent.
  Future<void> _finish({required bool publish, required VisibilityEnum visibility}) async {
    final private = visibility == VisibilityEnum.private;
    final chosen = visibility == _session.visibility ? null : visibility;
    // Read here: this page is another one once it's over, or gone when they leave it.
    final (tell, id) = (voiceOf(context), _session.id);
    final (messenger, navigator) = (
      ScaffoldMessenger.of(context),
      Navigator.of(context, rootNavigator: true),
    );
    final (route, about) = (ModalRoute.of(context), aboutLive(id));
    final (recorder, sounds, video, actions, kept) = (
      ref.read(soundRecorderProvider.notifier),
      ref.read(soundsProvider.notifier),
      ref.read(videoRecorderProvider.notifier),
      ref.read(liveActionsProvider),
      ref.read(keptProvider.notifier),
    );
    final app = ProviderScope.containerOf(context, listen: false);
    final (sound, film) = (recorder.of == about, video.of == about);
    final later = _later = Completer<void>();
    void now(int? moments) {
      if (!mounted) return;
      setState(
        () => _finishing = (
          publish: publish,
          private: private,
          recorded: sound || film,
          moments: moments,
        ),
      );
    }

    now(null);
    try {
      await Future.wait([if (sound) recorder.stop(), if (film) video.stop()]);
      // Its last still goes along with everything else.
      await video.told;
    } on Object catch (error) {
      debugPrint('Finishing: $error'); // what was recorded is kept
    }
    final keeps = await kept.keeps();
    if (mounted) {
      _canLeave = keeps;
      now(ref.read(liveOutboxProvider).waiting.where((one) => one.sessionId == id).length);
    }
    final LiveSessionDetail? ended;
    try {
      ended = await (publish
          ? actions.finish(id, visibility: chosen, later: later.future)
          : actions.cancel(id, later: later.future));
    } on Object catch (error) {
      if (mounted) setState(() => _finishing = null);
      return tell(describeApiError(error));
    }
    // This page shows the creation now.
    if (ended == null) {
      tell(
        !app.read(keptProvider).offline
            ? tr('The rest is sent by itself, also later.')
            : private
            ? tr('Kept on this phone. It’s sent once you’re online again.')
            : publish
            ? tr('It’s published once you’re online again.')
            : tr('It’s a draft now. For who’s watching it ends once you’re online again.'),
      );
    }
    final comes = sound && recorder.comes;
    final heard = comes ? null : await sounds.of(about);
    if (!navigator.mounted || !comes && heard == null) return;
    // They went on to something else: it's said there, and doesn't come in between.
    if (!(route?.isCurrent ?? true)) {
      if (sound) SoundPanel.tellKept(messenger, navigator, [?heard], comes: comes);
      return;
    }
    await navigator.push<void>(
      comes ? SoundComingPage.route(about) : SoundSavedPage.route([heard!]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (_finishing case final now?) {
      return FinishingView(
        sessionId: session.id,
        name: session.name,
        now: now,
        onLater: _canLeave ? _leave : null,
      );
    }
    final top = MediaQuery.paddingOf(context).top + 8;
    final photos = [
      for (final entry in session.timeline)
        if (kindOf(entry) == MomentKind.photo) entry,
    ];
    final lastPhoto = photos.lastOrNull;
    final panelTop = top + 52;
    // The camera has nothing to type in: a keyboard is the status dialog's, over the page.
    final types = _mode != MakerMode.camera;
    // Writing takes all the room above the keyboard; what's below the stage waits.
    final typing = types && MediaQuery.viewInsetsOf(context).bottom > 0;
    final layout = StageLayout(
      // One height for every mode (the camera's), so switching never moves what's below;
      // the timeline under it takes the rest of the screen.
      stageHeight: (width, height) => typing
          ? height
          : makerStageHeight(
              width: width,
              maxHeight: height - _belowAtLeast(context) - MediaQuery.paddingOf(context).bottom,
              top: panelTop,
            ),
      stage: Stack(
        fit: StackFit.expand,
        children: [
          switch (_mode) {
            MakerMode.camera => CameraPanel(
              sessionId: session.id,
              title: session.name,
              top: panelTop,
              lastPhoto: lastPhoto?.thumbnail,
            ),
            MakerMode.text => TextPanel(
              sessionId: session.id,
              private: session.visibility == VisibilityEnum.private,
              top: panelTop,
              note: _note,
            ),
            MakerMode.material => MaterialPanel(
              sessionId: session.id,
              creationId: session.creationId,
              top: panelTop,
            ),
          },
          Positioned(
            left: 12,
            right: 12,
            top: top,
            child: StageTopBar(
              session: session,
              watching: widget.watching,
              onPeople: () => GuestsSheet.open(
                context,
                item: session.creationId,
                session: session.id,
                name: session.name,
                url: session.shareUrl,
              ),
              trailing: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                onPressed: _busy ? null : _end,
                child: Text(tr('Finish')),
              ),
            ),
          ),
          Positioned.fill(
            child: FlyingStickers(
              flying: ref.watch(liveSocketProvider(session.id).notifier).stickers,
            ),
          ),
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) {
                // As low as the viewfinder, under the buttons above it.
                final modes = panelTop + 12 + 3 * 54 + 14 + 44 + 8;
                final end = math.max(
                  viewfinderEnd(width: box.maxWidth, height: box.maxHeight, top: panelTop),
                  modes + StageRecordButton.height,
                );
                if (end > box.maxHeight) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: EdgeInsets.only(top: end - StageRecordButton.height),
                    child: StageRecordButton(about: aboutLive(session.id), title: session.name),
                  ),
                );
              },
            ),
          ),
          // Whatever is on the stage, it says that it's recording.
          if (_mode != MakerMode.camera)
            Positioned(left: makerRail, right: 12, top: panelTop + 2, child: const VideoGoesOn()),
          // In line with Home above them.
          Positioned(
            left: 12,
            top: panelTop + 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MakerModes(mode: _mode, onChanged: (mode) => setState(() => _mode = mode)),
                // Apart: not something the stage can be.
                const SizedBox(height: 14),
                StageButton(
                  icon: Icons.tune_rounded,
                  tooltip: tr('Live settings'),
                  onPressed: () => LiveSettingsSheet.open(context, session),
                ),
              ],
            ),
          ),
        ],
      ),
      below: [
        if (!typing) ...[
          LastActionBar(
            session: session,
            // The list opens on what the stage is making now.
            tab: switch (_mode) {
              MakerMode.camera when ref.watch(videoRecorderProvider.select((now) => now.on)) =>
                SessionList.videos,
              MakerMode.camera => SessionList.photos,
              MakerMode.text => SessionList.notes,
              MakerMode.material => SessionList.materials,
            },
          ),
          const SizedBox(height: 10),
          NowCard(
            status: session.status,
            heading: session.visibility == VisibilityEnum.private
                ? tr('Status')
                : tr('Status · seen by everyone watching'),
            onEdit: _status,
          ),
          const SizedBox(height: 10),
          Expanded(
            child: TimelineCard(
              session: session,
              selected: session.timeline.isEmpty ? null : session.timeline.length - 1,
              fill: true,
              running: true,
              lasted: ref.lasted(session),
            ),
          ),
        ],
      ],
    );
    return Scaffold(
      resizeToAvoidBottomInset: types,
      body: PackGround(child: layout),
    );
  }
}

/// Owns its controller, so it lives until the dialog has animated away.
class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.initial, required this.hint});

  final String title;
  final String initial;
  final String hint;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: Limits.liveStatus,
        // All of it can be read here.
        minLines: 1,
        maxLines: 4,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(hintText: widget.hint),
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (text) => Navigator.pop(context, text.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        TextButton(
          onPressed: () => Navigator.pop(context, _text.text.trim()),
          child: Text(tr('Save')),
        ),
      ],
    );
  }
}
