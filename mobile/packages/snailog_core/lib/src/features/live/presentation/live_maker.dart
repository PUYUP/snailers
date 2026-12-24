import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/network/api_errors.dart';
import '../../collection/application/collection_providers.dart';
import '../../collection/presentation/collection_widgets.dart' show ItemThumb, runAction;
import '../../collection/presentation/labels.dart';
import '../../collection/presentation/material_picker.dart' show isUsable;
import '../../modules/presentation/module_scope.dart';
import '../application/live_providers.dart';
import 'live_stage.dart';

/// What the maker's stage is for right now.
enum MakerMode { text, camera, material }

/// Room down the left of the maker's stage for the mode buttons (in line with Home);
/// every mode's content starts after it.
const makerRail = 72.0;

/// The device's cameras (a seam for tests, which have none).
final camerasProvider = Provider<Future<List<CameraDescription>> Function()>(
  (ref) => availableCameras,
);

/// The three modes, floating down the left of the stage.
class MakerModes extends StatelessWidget {
  const MakerModes({required this.mode, required this.onChanged, super.key});

  final MakerMode mode;
  final ValueChanged<MakerMode> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (value, icon, label) in const [
        (MakerMode.text, Icons.title_rounded, 'Text'),
        (MakerMode.camera, Icons.photo_camera_outlined, 'Camera'),
        (MakerMode.material, Icons.inventory_2_outlined, 'Material'),
      ]) ...[
        StageButton(
          icon: icon,
          tooltip: label,
          size: 48,
          selected: mode == value,
          onPressed: () => onChanged(value),
        ),
        const SizedBox(height: 10),
      ],
    ],
  );
}

/// The camera, in a rounded box beside the mode buttons, takes a photo on its own every
/// [interval] (30 s to 5 min), each one sent to the watchers at once. Pause, take one now, and the screen
/// stays on while it runs. Where there is no camera (a browser without one, a refused
/// permission) a photo can be picked instead.
class CameraPanel extends ConsumerStatefulWidget {
  const CameraPanel({required this.sessionId, required this.top, this.lastPhoto, super.key});

  final String sessionId;

  /// Room left at the top for the floating bar.
  final double top;
  final String? lastPhoto;

  @override
  ConsumerState<CameraPanel> createState() => _CameraPanelState();
}

class _CameraPanelState extends ConsumerState<CameraPanel> {
  static const _intervals = [30, 60, 120, 300];

  CameraController? _camera;
  String? _problem;
  Timer? _tick;
  int _interval = 60;
  int _remaining = 60;
  bool _paused = false;
  bool _taking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final cameras = await ref.read(camerasProvider)();
      if (cameras.isEmpty) throw CameraException('none', 'No camera on this device.');
      final back = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final camera = CameraController(back, ResolutionPreset.high, enableAudio: false);
      await camera.initialize();
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() => _camera = camera);
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _second());
      unawaited(WakelockPlus.enable().catchError((Object _) {}));
    } on Object catch (error) {
      if (mounted) setState(() => _problem = 'The camera isn’t available here.');
      debugPrint('Live camera: $error');
    }
  }

  void _second() {
    if (_paused || _taking) return;
    if (_remaining <= 1) {
      unawaited(_take());
      setState(() => _remaining = _interval);
    } else {
      setState(() => _remaining--);
    }
  }

  Future<void> _take() async {
    final camera = _camera;
    if (camera == null || _taking) return;
    setState(() => _taking = true);
    try {
      final photo = await camera.takePicture();
      await ref.read(liveActionsProvider).addUpdate(widget.sessionId, photo: photo);
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(describeApiError(error))));
      }
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<void> _pick() async {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2400,
      imageQuality: 88,
    );
    if (photo == null || !mounted) return;
    await runAction(
      context,
      () => ref.read(liveActionsProvider).addUpdate(widget.sessionId, photo: photo),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_camera?.dispose());
    if (_camera != null) unawaited(WakelockPlus.disable().catchError((Object _) {}));
    super.dispose();
  }

  String get _countdown => '${_remaining ~/ 60}:${(_remaining % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final camera = _camera;
    const white = TextStyle(color: Colors.white);
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.fromLTRB(makerRail, widget.top + 12, 12, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: const Color(0xFF20262F),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (camera != null)
                  FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: camera.value.previewSize?.height ?? 1080,
                      height: camera.value.previewSize?.width ?? 1440,
                      child: CameraPreview(camera),
                    ),
                  ),
                // The frame's corners, inside the box.
                for (final (alignment, edges) in const [
                  (Alignment.topLeft, (true, true)),
                  (Alignment.topRight, (true, false)),
                  (Alignment.bottomLeft, (false, true)),
                  (Alignment.bottomRight, (false, false)),
                ])
                  Positioned(
                    left: 16,
                    right: 16,
                    top: 16,
                    bottom: 150,
                    child: Align(
                      alignment: alignment,
                      child: _Corner(top: edges.$1, left: edges.$2),
                    ),
                  ),
                Center(
                  child: _problem == null
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _paused ? 'Auto photos are off' : 'Next photo in',
                              style: white.copyWith(fontSize: 15),
                            ),
                            Text(
                              _paused ? 'Paused' : (camera == null ? '…' : _countdown),
                              style: white.copyWith(fontSize: 44, fontWeight: FontWeight.w700),
                            ),
                          ],
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _problem!,
                                textAlign: TextAlign.center,
                                style: white.copyWith(fontSize: 17),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.tonal(
                                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                                onPressed: _pick,
                                child: const Text('Choose a photo'),
                              ),
                            ],
                          ),
                        ),
                ),
                if (camera != null) ...[
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 104,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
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
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 18,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        StageButton(
                          icon: _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                          tooltip: _paused ? 'Resume auto photos' : 'Pause auto photos',
                          size: 52,
                          onPressed: () => setState(() => _paused = !_paused),
                        ),
                        const SizedBox(width: 40),
                        Semantics(
                          button: true,
                          label: 'Take one now',
                          excludeSemantics: true,
                          child: GestureDetector(
                            onTap: _taking ? null : _take,
                            child: Container(
                              width: 74,
                              height: 74,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 4),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _taking ? Colors.white54 : Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 40),
                        SizedBox.square(
                          dimension: 52,
                          child: widget.lastPhoto == null
                              ? null
                              : DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.white, width: 2),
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
                  ),
                ],
                if (_taking)
                  Positioned(
                    top: 16,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: StagePill(child: Text('Sending…', style: theme.textTheme.labelLarge)),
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
    final label = seconds < 60 ? '${seconds}s' : '${seconds ~/ 60}m';
    final spoken = seconds < 60 ? '$seconds seconds' : '${seconds ~/ 60} minutes';
    return Semantics(
      button: true,
      selected: selected,
      label: 'A photo every $spoken',
      excludeSemantics: true,
      child: Material(
        color: selected ? Colors.white : stageGlass,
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
                color: selected ? const Color(0xFF1C2230) : Colors.white,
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
/// left and of the right edge.
class TextPanel extends ConsumerStatefulWidget {
  const TextPanel({required this.sessionId, required this.top, super.key});

  final String sessionId;
  final double top;

  @override
  ConsumerState<TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends ConsumerState<TextPanel> {
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    final text = _note.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => ref.read(liveActionsProvider).addUpdate(widget.sessionId, note: text),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _note.clear();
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
              // Choosing Text means writing: the keyboard comes up at once.
              autofocus: true,
              maxLines: null,
              expands: true,
              maxLength: 500,
              textAlignVertical: TextAlignVertical.top,
              textCapitalization: TextCapitalization.sentences,
              style: theme.textTheme.headlineMedium?.copyWith(fontSize: 26, height: 1.35),
              decoration: const InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                labelText: 'A note for the people watching',
                hintText: 'What are you doing, what’s next…',
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          Positioned(
            right: 16,
            bottom: 20,
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 52),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 24),
              ),
              onPressed: _busy ? null : _post,
              child: const Text('Post note'),
            ),
          ),
        ],
      ),
    );
  }
}

/// This hobby's materials and tools that can be used now: "Use 1" records it in the
/// creation at once (stock goes down); the bar under the stage offers Undo.
class MaterialPanel extends ConsumerWidget {
  const MaterialPanel({
    required this.sessionId,
    required this.creationId,
    required this.top,
    super.key,
  });

  final String sessionId;
  final String creationId;
  final double top;

  Future<void> _use(BuildContext context, WidgetRef ref, Item item) async {
    ItemPart? part;
    if (item.kind.tracksStock) {
      final left = [
        for (final p in item.parts)
          if (p.quantity > 0) p,
      ];
      part = left.length == 1 ? left.single : await _chooseDesign(context, item, left);
      if (part == null) return;
    }
    if (!context.mounted) return;
    await runAction(context, () async {
      await ref
          .read(collectionActionsProvider)
          .useMaterial(
            UsageCreateRequest(
              creation: creationId,
              material: item.id,
              part: part?.id,
              quantity: item.kind.tracksStock ? 1 : null,
            ),
          );
      // The maker sees it at once in the bar and timeline, socket or not.
      ref.invalidate(liveSessionProvider(sessionId));
    });
  }

  Future<ItemPart?> _chooseDesign(BuildContext context, Item item, List<ItemPart> parts) =>
      showModalBottomSheet<ItemPart>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('Which design?', style: Theme.of(context).textTheme.titleMedium),
              ),
              for (final part in parts)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(part.name.isEmpty ? item.name : part.name),
                  trailing: Text('${part.quantity} left'),
                  onTap: () => Navigator.pop(context, part),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final query = ItemQuery(
      module: ModuleScope.moduleOf(context),
      inventory: true,
      status: StatusEnum.active,
    );
    final items = ref.watch(itemsProvider(query));
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.fromLTRB(makerRail, top + 12, 12, 84),
        child: Align(
          alignment: Alignment.topCenter,
          child: Card(
            child: switch (items) {
              AsyncData(:final value) => _list(context, ref, [
                for (final item in value.items)
                  if (isUsable(item)) item,
              ]),
              AsyncError() => const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Could not load your materials.'),
              ),
              _ => const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            },
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, WidgetRef ref, List<Item> usable) {
    final theme = Theme.of(context);
    if (usable.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text('Nothing to use: materials need stock and tools must be in use.'),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: usable.length,
      separatorBuilder: (_, _) => const Divider(indent: 12, endIndent: 12),
      itemBuilder: (context, index) {
        final item = usable[index];
        final left = item.kind.tracksStock
            ? '${item.parts.fold(0, (sum, part) => sum + part.quantity)} left'
            : 'Tool';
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
                    Text(item.name, style: theme.textTheme.titleSmall),
                    Text(left, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () => _use(context, ref, item),
                child: const Text('Use 1'),
              ),
            ],
          ),
        );
      },
    );
  }
}
