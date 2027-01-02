import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import '../../../ui/limits.dart';
import '../../../ui/list_end.dart';
import '../../../ui/search_box.dart';
import '../../../ui/skeleton.dart';
import '../../collection/application/collection_providers.dart';
import '../../collection/presentation/collection_widgets.dart' show ItemThumb, photoFrom, runAction;
import '../../collection/presentation/designs.dart' show chooseDesign;
import '../../collection/presentation/labels.dart';
import '../../modules/presentation/module_scope.dart';
import '../application/live_providers.dart';
import '../application/speech_input.dart';
import '../../sound/sound_piece.dart';
import '../../sound/sound_recorder.dart';
import '../../video/stage_camera.dart';
import '../../video/video_controls.dart';
import '../../video/video_recorder.dart';
import 'live_stage.dart';
import '../../../i18n/tr.dart';

/// What the maker's stage is for right now.
enum MakerMode { text, camera, material }

/// Room down the left of the maker's stage for the mode buttons (in line with Home);
/// every mode's content starts after it.
const makerRail = 72.0;

/// Where the viewfinder ends on a stage of [height]: what's beside it ends there too.
double viewfinderEnd({required double width, required double height, required double top}) =>
    top + 12 + math.min((width - makerRail - 12) * 4 / 3, math.max(0, height - top - 24));

/// The camera controls' height (interval choices, gap, buttons) under the viewfinder.
const cameraControlsHeight = 36.0 + 14 + 68;

/// The maker's stage height in every mode: the camera's (a 3:4 viewfinder as wide as the
/// content, plus its controls where they fit under it), so switching between camera,
/// text and materials never moves what's below the stage.
double makerStageHeight({required double width, required double maxHeight, required double top}) {
  final room = maxHeight - top - 24;
  final viewfinder = (width - makerRail - 12) * 4 / 3;
  final content = room - viewfinder >= cameraControlsHeight + 16
      ? viewfinder + 16 + cameraControlsHeight
      : math.min(viewfinder, room);
  return math.min(maxHeight, top + 12 + content + 12);
}

/// The three modes, floating down the left of the stage.
class MakerModes extends StatelessWidget {
  const MakerModes({required this.mode, required this.onChanged, super.key});

  final MakerMode mode;
  final ValueChanged<MakerMode> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (value, icon, label) in [
        (MakerMode.text, Icons.title_rounded, tr('Text')),
        (MakerMode.camera, Icons.photo_camera_outlined, tr('Camera')),
        (MakerMode.material, Icons.inventory_2_outlined, tr('Material')),
      ]) ...[
        StageButton(
          icon: icon,
          tooltip: label,
          selected: mode == value,
          onPressed: () => onChanged(value),
        ),
        const SizedBox(height: 10),
      ],
    ],
  );
}

/// The camera, in a 3:4 viewfinder as wide as the materials card, with its controls
/// floating at the bottom of the preview, takes a photo on its own every
/// [interval] (30 s to 5 min), each one sent to the watchers at once. Pause, take one now, and the screen
/// stays on while it runs. Where there is no camera (a browser without one, a refused
/// permission) a photo can be picked instead.
class CameraPanel extends ConsumerStatefulWidget {
  const CameraPanel({
    required this.sessionId,
    required this.title,
    required this.top,
    this.lastPhoto,
    super.key,
  });

  final String sessionId;

  /// What's being made.
  final String title;

  /// Room left at the top for the floating bar.
  final double top;
  final String? lastPhoto;

  @override
  ConsumerState<CameraPanel> createState() => _CameraPanelState();
}

class _CameraPanelState extends ConsumerState<CameraPanel> {
  static const _intervals = [30, 60, 120, 300];

  Timer? _tick;
  int _interval = 60;
  int _remaining = 60;
  bool _paused = false;
  bool _taking = false;

  /// Photos or a video: never both.
  late bool _video = ref.read(videoRecorderProvider).on;

  late final StageCamera _camera = ref.read(stageCameraProvider.notifier);

  @override
  void initState() {
    super.initState();
    _aim();
    _camera.watch(this);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _second());
  }

  void _turnTo({required bool video}) {
    setState(() {
      _video = video;
      _remaining = _interval;
    });
    _aim();
  }

  void _aim() => _camera.turnTo((
    film: _video,
    heard: _video && ref.read(videoRecorderProvider.notifier).heard,
  ));

  void _second() {
    // It waits where it is as long as the camera is closed.
    if (_paused || _taking || _video || ref.read(stageCameraProvider).lens == null) return;
    if (_remaining <= 1) {
      unawaited(_take());
      setState(() => _remaining = _interval);
    } else {
      setState(() => _remaining--);
    }
  }

  Future<void> _take() async {
    final lens = ref.read(stageCameraProvider).lens;
    if (lens == null || _taking) return;
    setState(() => _taking = true);
    try {
      final photo = await lens.photo();
      // Sent on its own time: a slow connection never holds up the next one.
      if (mounted) unawaited(runAction(context, () => _add(photo)));
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(describeApiError(error))));
      }
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<void> _add(XFile photo) =>
      ref.read(liveActionsProvider).addUpdate(widget.sessionId, photo: photo);

  Future<void> _pick() async {
    final photo = await photoFrom(context, ImageSource.gallery);
    if (photo == null || !mounted) return;
    await runAction(context, () => _add(photo));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _camera.leave(this);
    super.dispose();
  }

  String get _countdown => '${_remaining ~/ 60}:${(_remaining % 60).toString().padLeft(2, '0')}';

  static const _controlsHeight = cameraControlsHeight;
  static const _controlsRoom = cameraControlsHeight + 16;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final StageCameraNow(:lens, :failed) = ref.watch(stageCameraProvider);
    // Sound or a video: whoever records the one isn't offered the other.
    final films =
        ref.watch(videoIsThereProvider) &&
        (!ref.watch(soundHereProvider) || ref.watch(videoRecorderProvider.select((now) => now.on)));
    // While it records there's nothing to choose.
    final offers = films && !ref.watch(videoRecorderProvider.select((now) => now.on));
    ref.listen(soundHereProvider, (_, here) {
      if (here && _video && !ref.read(videoRecorderProvider).on) _turnTo(video: false);
    });
    const white = TextStyle(color: Colors.white);
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.fromLTRB(makerRail, widget.top + 12, 12, 12),
        child: LayoutBuilder(
          builder: (context, box) {
            // As wide as the materials card, 3:4 (a portrait photo) where it fits; the
            // controls go under it when there's room, so the space isn't left empty.
            final full = box.maxWidth * 4 / 3;
            final below = box.maxHeight - full >= _controlsRoom;
            final viewfinder = full.clamp(0.0, box.maxHeight);
            // Only as tall as it needs: what's under the stage moves up to meet it.
            return SizedBox(
              height: viewfinder + (below ? 16 + _controlsHeight : 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: box.maxWidth,
                    height: viewfinder,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: ColoredBox(
                        color: const Color(0xFF2A2420),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (lens != null)
                              FittedBox(
                                fit: BoxFit.cover,
                                clipBehavior: Clip.hardEdge,
                                child: SizedBox.fromSize(size: lens.size, child: lens.view()),
                              ),
                            for (final (alignment, edges) in const [
                              (Alignment.topLeft, (true, true)),
                              (Alignment.topRight, (true, false)),
                              (Alignment.bottomLeft, (false, true)),
                              (Alignment.bottomRight, (false, false)),
                            ])
                              Positioned.fill(
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Align(
                                    alignment: alignment,
                                    child: _Corner(top: edges.$1, left: edges.$2),
                                  ),
                                ),
                              ),
                            if (failed)
                              Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        tr('The camera isn’t available here.'),
                                        textAlign: TextAlign.center,
                                        style: white.copyWith(fontSize: 16),
                                      ),
                                      const SizedBox(height: 12),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size(0, 44),
                                        ),
                                        onPressed: _pick,
                                        child: Text(tr('Choose a photo')),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else if (_video)
                              Positioned.fill(
                                child: VideoSays(under: below ? 0 : VideoControls.height + 14),
                              )
                            else
                              Positioned(
                                top: 12,
                                left: 12,
                                right: 12,
                                child: Center(
                                  child: StagePill(
                                    child: Text(
                                      _taking
                                          ? tr('Taking a photo…')
                                          : _paused
                                          ? tr('Auto photos paused')
                                          : lens == null
                                          ? tr('Opening the camera…')
                                          : tr('Next photo in {countdown}', {
                                              'countdown': _countdown,
                                            }),
                                    ),
                                  ),
                                ),
                              ),
                            // On a short phone the controls float on the preview, like a camera
                            // app; with room to spare they sit under it (see below).
                            if (lens != null && offers && below)
                              Positioned(
                                left: 8,
                                right: 8,
                                bottom: 14,
                                child: Center(child: _choice()),
                              ),
                            if (lens != null && !below)
                              Positioned(
                                left: 8,
                                right: 8,
                                bottom: 14,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (offers) ...[_choice(), const SizedBox(height: 12)],
                                    _controls(onPreview: true),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (below && lens != null) ...[
                    const SizedBox(height: 16),
                    _controls(onPreview: false),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _choice() => PhotoOrVideo(
    video: _video,
    // What's being recorded is stopped first, on purpose.
    onChanged: ref.watch(videoRecorderProvider.select((now) => now.on))
        ? null
        : (video) => _turnTo(video: video),
  );

  /// Interval choices, then Pause, the shutter and the last photo.
  Widget _controls({required bool onPreview}) {
    if (_video) {
      return VideoControls(
        about: aboutLive(widget.sessionId),
        title: widget.title,
        onPreview: onPreview,
      );
    }
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            children: [
              for (final seconds in _intervals) ...[
                _IntervalChip(
                  seconds: seconds,
                  selected: seconds == _interval,
                  onTap: () => setState(() {
                    _interval = seconds;
                    _remaining = seconds;
                  }),
                ),
                if (seconds != _intervals.last) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            StageButton(
              icon: _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              tooltip: _paused ? tr('Resume auto photos') : tr('Pause auto photos'),
              onPressed: () => setState(() => _paused = !_paused),
            ),
            const SizedBox(width: 32),
            Semantics(
              button: true,
              label: tr('Take one now'),
              excludeSemantics: true,
              child: GestureDetector(
                onTap: _taking ? null : _take,
                child: Container(
                  width: 68,
                  height: 68,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: onPreview ? Colors.white : colors.primary, width: 4),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _taking
                          ? colors.outline
                          : onPreview
                          ? Colors.white
                          : colors.primary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 32),
            SizedBox.square(
              dimension: 44,
              child: widget.lastPhoto == null
                  ? null
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: onPreview ? Colors.white : colors.outline,
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: ItemThumb(
                        photoUrl: widget.lastPhoto,
                        kind: KindEnum.creation,
                        radius: 6,
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Corner extends StatelessWidget {
  const _Corner({required this.top, required this.left});

  final bool top;
  final bool left;

  @override
  Widget build(BuildContext context) {
    const side = BorderSide(color: Color(0xD9FFFFFF), width: 3);
    return SizedBox.square(
      dimension: 30,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: top ? side : BorderSide.none,
            bottom: top ? BorderSide.none : side,
            left: left ? side : BorderSide.none,
            right: left ? BorderSide.none : side,
          ),
        ),
      ),
    );
  }
}

class _IntervalChip extends StatelessWidget {
  const _IntervalChip({required this.seconds, required this.selected, required this.onTap});

  final int seconds;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = seconds < 60 ? tr('{n}s', {'n': seconds}) : tr('{n}m', {'n': seconds ~/ 60});
    final spoken = seconds < 60
        ? tr('{seconds} seconds', {'seconds': seconds})
        : tr('{x} minutes', {'x': seconds ~/ 60});
    return Semantics(
      button: true,
      selected: selected,
      label: tr('A photo every {spoken}', {'spoken': spoken}),
      excludeSemantics: true,
      child: Material(
        color: selected ? Theme.of(context).colorScheme.tertiary : stageGlass,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 52, minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: selected ? Theme.of(context).colorScheme.onTertiary : Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A note, typed right on the stage in large type, kept clear of the mode buttons on the
/// left and of the right edge. It can be spoken too: the words land in the note, to read
/// over and correct; nothing is sent until Post note.
class TextPanel extends ConsumerStatefulWidget {
  const TextPanel({
    required this.sessionId,
    required this.top,
    required this.note,
    this.private = false,
    super.key,
  });

  final String sessionId;

  /// Nobody else reads along.
  final bool private;
  final double top;

  /// What's written so far; it outlives the panel.
  final TextEditingController note;

  @override
  ConsumerState<TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends ConsumerState<TextPanel> {
  static const _maxLength = Limits.liveNote;

  TextEditingController get _note => widget.note;
  final _focus = FocusNode();
  late final SpeechInput _speech = ref.read(speechInputProvider);
  bool _busy = false;
  bool _listening = false;

  /// There's one microphone: the recording waits while someone dictates.
  late final SoundRecorder _recorder = ref.read(soundRecorderProvider.notifier);

  /// Spoken words were added and not posted yet: worth reading over.
  bool _spoken = false;

  /// Counts listens and edits, so late words never overwrite what was typed since.
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    // Read now: a provider can't be read any more in dispose.
    _speech;
    _recorder;
  }

  @override
  void dispose() {
    if (_spoken || _listening) unawaited(_speech.cancel().catchError((Object _) {}));
    if (_listening) scheduleMicrotask(() => unawaited(_recorder.comeBack()));
    _focus.dispose();
    super.dispose();
  }

  Future<void> _listen() async {
    final turn = ++_turn;
    final before = _note.text.trimRight();
    _focus.unfocus(); // the keyboard would cover the words coming in
    setState(() => _listening = true);
    await _recorder.makeWay();
    if (!mounted || turn != _turn || !_listening) return _recorder.comeBack();
    await _speech.listen(
      locale: ref.read(speechLocaleProvider).toLanguageTag(),
      onWords: (words) {
        final heard = words.trim();
        if (!mounted || turn != _turn || heard.isEmpty) return;
        final all = before.isEmpty ? heard : '$before $heard';
        final text = all.characters.take(_maxLength).toString();
        _note.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
        if (!_spoken) setState(() => _spoken = true);
        if (_listening && all.characters.length >= _maxLength) unawaited(_speech.stop());
      },
      onEnd: (problem) {
        unawaited(_recorder.comeBack());
        if (!mounted || turn != _turn) return;
        setState(() => _listening = false);
        if (problem != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
        }
      },
    );
  }

  Future<void> _stop() async {
    setState(() => _listening = false);
    await _speech.stop();
  }

  Future<void> _post() async {
    final text = _note.text.trim();
    if (text.isEmpty || _busy || _listening) return;
    _turn++;
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => ref.read(liveActionsProvider).addUpdate(widget.sessionId, note: text),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _note.clear();
      _focus.unfocus(); // the timeline is back, the note on it
      setState(() => _spoken = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerLow,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            // Clear of the mode buttons on the left, and off the right edge.
            padding: EdgeInsets.fromLTRB(makerRail + 4, widget.top + 16, 24, 88),
            child: TextField(
              key: const Key('live-note'),
              controller: _note,
              focusNode: _focus,
              readOnly: _listening,
              onChanged: (_) => _turn++,
              // Choosing Text means writing: the keyboard comes up at once.
              autofocus: true,
              maxLines: null,
              expands: true,
              maxLength: _maxLength,
              textAlignVertical: TextAlignVertical.top,
              textCapitalization: TextCapitalization.sentences,
              style: theme.textTheme.headlineMedium?.copyWith(fontSize: 26, height: 1.35),
              decoration: InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                labelText: _listening
                    ? tr('Listening… speak now')
                    : _spoken
                    ? tr('Read it over, then post')
                    : widget.private
                    ? tr('Note')
                    : tr('A note for the people watching'),
                // On top also when it's empty and the keyboard is away, not halfway down.
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: tr('What are you doing, what’s next…'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          Positioned(
            left: makerRail + 4,
            right: 16,
            bottom: 20,
            child: Align(
              alignment: Alignment.centerRight,
              // Shrinks to fit a narrow phone.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _LanguageButton(enabled: !_listening),
                    const SizedBox(width: 4),
                    _MicButton(
                      listening: _listening,
                      onPressed: _busy ? null : (_listening ? _stop : _listen),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        fixedSize: const Size.fromHeight(_noteButtonHeight),
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                      ),
                      onPressed: _busy || _listening ? null : _post,
                      child: Text(tr('Post note')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Height of what's along the bottom of the note: the microphone is as tall as Post note.
const _noteButtonHeight = 56.0;

/// Speak a note, or stop: red while the microphone is on.
class _MicButton extends StatelessWidget {
  const _MicButton({required this.listening, required this.onPressed});

  final bool listening;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    tooltip: listening ? tr('Stop listening') : tr('Speak your note'),
    style: IconButton.styleFrom(
      fixedSize: const Size.square(_noteButtonHeight),
      backgroundColor: listening ? const Color(0xFFC62828) : null,
      foregroundColor: listening ? Colors.white : null,
    ),
    onPressed: onPressed,
    icon: Icon(listening ? Icons.stop_rounded : Icons.mic_none_rounded, size: 26),
  );
}

/// The language notes are spoken in ("ID"), to change it: recognizers need to know.
class _LanguageButton extends ConsumerWidget {
  const _LanguageButton({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(speechLocaleProvider);
    final theme = Theme.of(context);
    return PopupMenuButton<Locale>(
      tooltip: tr('Spoken language: {speechLanguage}', {'speechLanguage': speechLanguage(chosen)}),
      enabled: enabled,
      initialValue: chosen,
      onSelected: ref.read(speechLocaleProvider.notifier).choose,
      itemBuilder: (_) => [
        for (final locale in speechLocales())
          PopupMenuItem(value: locale, child: Text(speechLanguage(locale))),
      ],
      child: SizedBox(
        width: 44,
        height: _noteButtonHeight,
        child: Center(
          child: Text(
            chosen.languageCode.toUpperCase(),
            style: theme.textTheme.titleSmall?.copyWith(
              color: enabled ? theme.colorScheme.primary : theme.disabledColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// Height of "Use 1" in the materials list.
const _useHeight = 34.0;

/// This hobby's materials and tools that can be used now: "Use 1" records it in the
/// creation at once (stock goes down); the bar under the stage offers Undo.
class MaterialPanel extends ConsumerStatefulWidget {
  const MaterialPanel({
    required this.sessionId,
    required this.creationId,
    required this.top,
    super.key,
  });

  final String sessionId;
  final String creationId;
  final double top;

  @override
  ConsumerState<MaterialPanel> createState() => _MaterialPanelState();
}

class _MaterialPanelState extends ConsumerState<MaterialPanel> {
  /// What's searched for: name or notes, or "#tag". Hundreds of pens stay findable.
  String _search = '';

  /// Being recorded: a second tap on a slow connection isn't a second one used.
  final _using = <String>{};

  Future<void> _use(Item item) async {
    if (_using.contains(item.id)) return;
    ItemPart? part;
    if (item.kind.tracksStock) {
      final left = [
        for (final p in item.parts)
          if (p.quantity > 0) p,
      ];
      part = left.length == 1 ? left.single : await chooseDesign(context, left);
      if (part == null || !mounted) return;
    }
    setState(() => _using.add(item.id));
    final actions = ref.read(collectionActionsProvider);
    final live = ref.read(liveActionsProvider);
    await runAction(context, () async {
      await actions.useMaterial(
        UsageCreateRequest(
          creation: widget.creationId,
          material: item.id,
          part: part?.id,
          quantity: item.kind.tracksStock ? 1 : null,
        ),
      );
      // The maker sees it at once in the bar and timeline, socket or not.
      live.refreshStage(widget.sessionId);
    });
    if (mounted) setState(() => _using.remove(item.id));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = ItemQuery(
      module: ModuleScope.moduleOf(context),
      inventory: true,
      usable: true,
    ).searching(_search);
    final items = ref.watch(itemsProvider(query));
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.fromLTRB(makerRail, widget.top + 12, 12, 12),
        child: Align(
          alignment: Alignment.topCenter,
          child: Card(
            // A thin shadow lifts the list off the page.
            elevation: 6,
            shadowColor: Colors.black.withValues(alpha: 0.5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: SearchBox(
                    fieldKey: const Key('material-search'),
                    hint: tr('Search, or #hashtag'),
                    small: true,
                    onChanged: (text) => setState(() => _search = text),
                  ),
                ),
                Flexible(
                  child: switch (items) {
                    AsyncValue(:final value?) => _list(value, query),
                    AsyncError() => Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(tr('Could not load your materials.')),
                          TextButton(
                            onPressed: () => ref.invalidate(itemsProvider(query)),
                            child: Text(tr('Try again')),
                          ),
                        ],
                      ),
                    ),
                    _ => const _MaterialsSkeleton(),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(Paged<Item> page, ItemQuery query) {
    final theme = Theme.of(context);
    final usable = page.items;
    if (usable.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          _search.isEmpty
              ? tr('Nothing to use: materials need stock and tools must be in use.')
              : tr('Nothing usable matches “{search}”.', {'search': _search}),
        ),
      );
    }
    void more() => ref.read(itemsProvider(query).notifier).loadMore();
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: usable.length + 1,
      separatorBuilder: (_, index) => index < usable.length - 1
          ? const Divider(indent: 12, endIndent: 12)
          : const SizedBox.shrink(),
      itemBuilder: (context, index) {
        if (index == usable.length) {
          return ListEnd(page: page, onMore: more, padding: const EdgeInsets.all(12));
        }
        nearEnd(page, index, more);
        final item = usable[index];
        final left = item.kind.tracksStock
            ? tr('{fold} left', {
                'fold': item.parts.fold<int>(0, (sum, part) => sum + part.quantity),
              })
            : tr('Tool');
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 40,
                child: ItemThumb(photoUrl: item.coverPhoto, kind: item.kind, iconSize: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(left, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // Small to look at; the theme keeps 48 px around it to tap.
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, _useHeight),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  textStyle: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: _using.contains(item.id) ? null : () => _use(item),
                child: Text(tr('Use 1')),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The materials list while it loads: rows shaped like the real ones (photo, name and
/// stock, "Use 1"), so nothing jumps when they arrive.
class _MaterialsSkeleton extends StatelessWidget {
  const _MaterialsSkeleton();

  /// Names differ in length; so do their stand-ins.
  static const _nameWidths = [140.0, 104.0, 124.0, 88.0, 132.0];

  @override
  Widget build(BuildContext context) => Skeleton(
    label: tr('Loading your materials'),
    child: ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: _nameWidths.length,
      separatorBuilder: (_, _) => const Divider(indent: 12, endIndent: 12),
      itemBuilder: (_, index) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const SkeletonBox(width: 40, height: 40, radius: 14),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: _nameWidths[index], height: 13),
                  const SizedBox(height: 8),
                  const SkeletonBox(width: 48, height: 10),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const SizedBox(
              height: kMinInteractiveDimension,
              child: Center(
                child: SkeletonBox(width: 66, height: _useHeight, radius: _useHeight / 2),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
