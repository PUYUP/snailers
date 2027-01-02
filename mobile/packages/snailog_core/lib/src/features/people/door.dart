import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_errors.dart' show isGone;
import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../collection/presentation/collection_widgets.dart';
import '../feed/application/feed_providers.dart' show feedActionsProvider, myProfileProvider;
import '../feed/presentation/feed_card.dart' show AuthorAvatar;
import 'people_providers.dart';

/// Where a link leads who may not see what's behind it (yet): whose it is, and a way to ask to
/// come in, or to follow them. Who's let in goes in by itself ([onOpen]).
class DoorPage extends ConsumerStatefulWidget {
  const DoorPage({required this.id, required this.gone, required this.onOpen, super.key});

  /// Of a creation, or of the live it's made in.
  final String id;

  /// There isn't even a door.
  final Widget gone;
  final void Function(Door door) onOpen;

  @override
  ConsumerState<DoorPage> createState() => _DoorState();
}

class _DoorState extends ConsumerState<DoorPage> {
  static const _every = Duration(seconds: 5);

  Timer? _poll;
  bool _busy = false;

  /// Once: whatever it leads to says for itself what's wrong with it.
  bool _opened = false;

  /// Behind another app nobody is waiting: looked at again when they're back.
  late final _seen = AppLifecycleListener(
    onHide: () => _poll?.cancel(),
    onShow: () {
      if (_waits) _look();
      _wait();
    },
  );

  Door? get _door => ref.read(doorProvider(widget.id)).value;
  bool get _waits => _door?.state == DoorStateEnum.asking;

  @override
  void initState() {
    super.initState();
    _seen;
  }

  @override
  void dispose() {
    _seen.dispose();
    _poll?.cancel();
    super.dispose();
  }

  void _look() => ref.invalidate(doorProvider(widget.id));

  void _wait() {
    _poll?.cancel();
    if (!_waits) return;
    _poll = Timer.periodic(_every, (_) => _look());
  }

  Future<void> _do(Future<void> Function() action) async {
    setState(() => _busy = true);
    await runAction(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _follow(String handle) => _do(() async {
    await ref.read(feedActionsProvider).follow(handle, on: true);
    if (mounted) _look();
  });

  @override
  Widget build(BuildContext context) {
    final door = ref.watch(doorProvider(widget.id));
    ref.listen(doorProvider(widget.id), (before, now) {
      if (now.value?.state != before?.value?.state) _wait();
      if (now.isLoading || _opened) return;
      if (now.value case final there? when there.state == DoorStateEnum.open) {
        _opened = true;
        widget.onOpen(there);
      }
    });
    return switch (door) {
      // Not for who's blocked, or it's private by now.
      AsyncValue(:final error?) when isGone(error) => widget.gone,
      AsyncValue(value: final there?) when there.state != DoorStateEnum.open => Scaffold(
        appBar: AppBar(),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: _words(there),
              ),
            ),
          ),
        ),
      ),
      _ => Scaffold(
        appBar: AppBar(),
        body: AsyncSection(
          value: door,
          onRetry: _look,
          builder: (_) => const Center(child: CircularProgressIndicator()),
        ),
      ),
    };
  }

  Widget _words(Door door) {
    final theme = Theme.of(context);
    final author = door.author, name = author.name;
    final live = door.liveSessionId != null;
    final followers = door.visibility == VisibilityEnum.followers;
    final profile = ref.watch(myProfileProvider).value;
    final nobody = profile != null && profile.handle == null;
    final (title, body) = switch (door.state) {
      DoorStateEnum.refused => (
        tr('This one isn’t open for you'),
        tr('It’s only for people {name} chose.', {'name': name}),
      ),
      DoorStateEnum.asking => (
        tr('{name} knows you’re here', {'name': name}),
        tr(
          'As soon as they let you in, it opens by itself. You can also close this: you’ll hear it.',
        ),
      ),
      _ when followers => (
        live
            ? tr('{name} is live for their followers', {'name': name})
            : tr('{name} shares this with their followers', {'name': name}),
        tr('Follow {name} and it opens.', {'name': name}),
      ),
      _ => (
        live
            ? tr('{name} is live for chosen people', {'name': name})
            : tr('{name} shares this with chosen people', {'name': name}),
        nobody
            ? tr('Pick a @handle first, so {name} knows who’s asking.', {'name': name})
            : tr('You can ask to come in. {name} sees your name and decides.', {'name': name}),
      ),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: switch (author.handle) {
            null => null,
            final handle => () => unawaited(context.push(Routes.author(handle))),
          },
          child: AuthorAvatar(name: name, url: author.avatar, size: 96),
        ),
        const SizedBox(height: 10),
        if (author.handle case final handle?)
          Text(
            '@$handle',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        const SizedBox(height: 18),
        Semantics(
          liveRegion: true,
          child: Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        ),
        const SizedBox(height: 10),
        Text(
          body,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 28),
        ...switch (door.state) {
          DoorStateEnum.refused => const <Widget>[],
          DoorStateEnum.asking => [
            const SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(height: 20),
            TextButton(
              onPressed: _busy ? null : () => unawaited(_ask(door, on: false)),
              child: Text(tr('Don’t ask any more')),
            ),
          ],
          _ when followers => [
            FilledButton(
              onPressed: switch (author.handle) {
                final handle? when !_busy => () => unawaited(_follow(handle)),
                _ => null,
              },
              child: Text(tr('Follow {name}', {'name': name})),
            ),
          ],
          _ when nobody => [
            FilledButton(
              onPressed: () => unawaited(context.push(Routes.editProfile)),
              child: Text(tr('Pick a handle')),
            ),
          ],
          _ => [
            FilledButton.icon(
              onPressed: _busy ? null : () => unawaited(_ask(door, on: true)),
              icon: const Icon(Icons.waving_hand_outlined, size: 20),
              label: Text(tr('Ask to come in')),
            ),
          ],
        },
      ],
    );
  }

  Future<void> _ask(Door door, {required bool on}) =>
      _do(() => ref.read(peopleActionsProvider).ask(widget.id, whose: door.author.name, on: on));
}
