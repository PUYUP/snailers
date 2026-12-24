import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../collection/presentation/labels.dart';
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../application/live_providers.dart';
import 'live_tab.dart' show LiveDot, duration;
import '../../../ui/responsive.dart';

/// A live session: the maker's controls (status, material, photo, note, finish), or a
/// follower's view, refreshed every few seconds while it's live.
class LiveSessionPage extends ConsumerStatefulWidget {
  const LiveSessionPage({required this.sessionId, super.key});

  final String sessionId;

  @override
  ConsumerState<LiveSessionPage> createState() => _LiveSessionPageState();
}

class _LiveSessionPageState extends ConsumerState<LiveSessionPage> {
  static const _refreshEvery = Duration(seconds: 15);
  Timer? _poll;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(_refreshEvery, (_) {
      if (ref.read(liveSessionProvider(widget.sessionId)).value?.isLive ?? false) {
        ref.invalidate(liveSessionProvider(widget.sessionId));
      }
    });
    // The elapsed time ticks every minute.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(liveSessionProvider(widget.sessionId));
    return Scaffold(
      appBar: AppBar(),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(liveSessionProvider(widget.sessionId).future),
        child: AsyncSection(
          value: session,
          onRetry: () => ref.invalidate(liveSessionProvider(widget.sessionId)),
          builder: (session) => _Body(session: session),
        ),
      ),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.session});

  final LiveSessionDetail session;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  bool _busy = false;
  bool _revealed = false;

  LiveSessionDetail get _session => widget.session;
  bool get _controls => _session.mine && _session.isLive;

  Future<void> _do(Future<void> Function(LiveActions actions) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await runAction(context, () => action(ref.read(liveActionsProvider)));
    if (mounted) setState(() => _busy = false);
  }

  Future<String?> _ask(String title, {String initial = '', String hint = ''}) => showDialog<String>(
    context: context,
    builder: (_) => _TextDialog(title: title, initial: initial, hint: hint),
  );

  Future<void> _status() async {
    final text = await _ask('What are you doing?', initial: _session.status, hint: 'Gluing washi');
    if (text != null) await _do((a) => a.setStatus(_session.id, text));
  }

  Future<void> _note() async {
    final text = await _ask('Add a note', hint: 'Base layer done');
    if (text != null && text.isNotEmpty) await _do((a) => a.addUpdate(_session.id, note: text));
  }

  Future<void> _photo() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 2400,
      imageQuality: 88,
    );
    if (file != null) await _do((a) => a.addUpdate(_session.id, photo: file));
  }

  Future<void> _finish() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Finish and publish?'),
        content: const Text(
          'The session ends and your creation is published. Without photos of its own, '
          'the last timeline photo becomes its cover.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not yet')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Publish')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    LiveSessionDetail? finished;
    await _do((a) async => finished = await a.finish(_session.id));
    if (finished case final done? when mounted) {
      context.pushReplacement(Routes.item(done.creationId));
    }
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End without publishing?'),
        content: const Text('The creation stays in your drafts (Me → Drafts).'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep going'),
          ),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('End')),
        ],
      ),
    );
    if (confirmed == true && mounted) await _do((a) => a.cancel(_session.id));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final session = _session;
    final elapsed = (session.endedAt ?? DateTime.now()).difference(session.startedAt);
    final timeline = session.timeline.reversed.toList(); // newest first
    final blurred = session.sensitive && !session.mine && !_revealed;

    return ListView(
      padding: readable(context, const EdgeInsets.fromLTRB(24, 0, 24, 48)),
      children: [
        Row(
          children: [
            AuthorAvatar(name: session.author.name, url: session.author.avatar, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                session.author.handle == null ? session.author.name : '@${session.author.handle}',
                style: muted,
              ),
            ),
            if (session.isLive) const LiveDot(),
          ],
        ),
        const SizedBox(height: 16),
        Text(session.name, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 6),
        Text(
          session.isLive
              ? '${duration(elapsed)} so far'
              : '${session.finished ? 'Finished' : 'Ended'} after ${duration(elapsed)}',
          style: muted,
        ),
        if (session.status.isNotEmpty || _controls) ...[
          const SizedBox(height: 16),
          InkWell(
            onTap: _controls ? _status : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                session.status.isEmpty ? 'Tap to say what you’re doing' : '“${session.status}”',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 24,
                  color: session.status.isEmpty ? theme.colorScheme.onSurfaceVariant : null,
                ),
              ),
            ),
          ),
        ],
        if (_controls) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              for (final (icon, label, onTap) in [
                (
                  Icons.style_outlined,
                  'Material',
                  () => context.push(Routes.useMaterial(session.creationId)),
                ),
                (Icons.photo_camera_outlined, 'Photo', _photo),
                (Icons.notes_outlined, 'Note', _note),
              ])
                Expanded(
                  child: TextButton.icon(
                    onPressed: _busy ? null : onTap,
                    icon: Icon(icon, size: 18),
                    label: Text(label),
                  ),
                ),
            ],
          ),
        ],
        const SectionHeader('Timeline'),
        if (timeline.isEmpty) Text('Nothing yet.', style: muted),
        for (final entry in timeline)
          _Entry(entry: entry, blurred: blurred, onReveal: () => setState(() => _revealed = true)),
        if (_controls) ...[
          const SizedBox(height: 32),
          PrimaryButton(label: 'Finish & publish', busy: _busy, onPressed: _finish),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : _cancel,
            child: const Text('End without publishing'),
          ),
        ],
        if (session.mine && !session.isLive) ...[
          const SizedBox(height: 32),
          OutlinedButton(
            onPressed: () => context.push(Routes.item(session.creationId)),
            child: Text(session.finished ? 'Open the creation' : 'Open the draft'),
          ),
        ],
      ],
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry, required this.blurred, required this.onReveal});

  final TimelineEntry entry;
  final bool blurred;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()));
    final isMaterial = entry.kind == TimelineKindEnum.material;
    final kind = KindEnum.fromJson(entry.materialKind ?? 'consumable');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              time,
              style: muted?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isMaterial)
                  Row(
                    children: [
                      Icon(kind.icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(switch (entry.materialName) {
                          null => 'Used a private ${kind.label.toLowerCase()}',
                          final name => [
                            'Used',
                            if (entry.quantity case final quantity?)
                              entry.partName == null
                                  ? '$quantity ×'
                                  : '$quantity × ${entry.partName} from',
                            name,
                          ].join(' '),
                        }, style: theme.textTheme.bodyMedium),
                      ),
                    ],
                  ),
                if (entry.thumbnail case final url?) ...[
                  AspectRatio(
                    aspectRatio: printRatio(entry.aspectRatio?.toDouble()),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRRect(
                          clipBehavior: blurred ? Clip.hardEdge : Clip.none,
                          child: ImageFiltered(
                            enabled: blurred,
                            imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                            child: ItemThumb(photoUrl: url, kind: KindEnum.creation),
                          ),
                        ),
                        if (blurred)
                          Center(
                            child: TextButton(
                              onPressed: onReveal,
                              child: const Text('Sensitive · Tap to view'),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (entry.note.isNotEmpty) const SizedBox(height: 6),
                ],
                if (entry.note.isNotEmpty)
                  Text(
                    isMaterial ? '“${entry.note}”' : entry.note,
                    style: isMaterial ? muted : theme.textTheme.bodyMedium,
                  ),
              ],
            ),
          ),
        ],
      ),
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
        maxLength: 140,
        decoration: InputDecoration(hintText: widget.hint),
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (text) => Navigator.pop(context, text.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, _text.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
