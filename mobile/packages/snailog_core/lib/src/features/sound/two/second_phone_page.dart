import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../i18n/tr.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/brand.dart';
import '../../../ui/responsive.dart';
import '../sound_panel.dart' show soundWave;
import '../sound_recorder.dart';
import '../sound_widgets.dart';
import 'passing.dart';
import 'second_phone.dart';

/// On the phone beside the paper: whether it should listen, then what it hears, in the dark so
/// it doesn't shine on the page, and then that it's on its way to the main phone.
class SecondPhonePage extends ConsumerWidget {
  const SecondPhonePage({super.key});

  static Route<void> route() =>
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => const SecondPhonePage());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(secondPhoneProvider);
    final asks = switch (now.phase) {
      SecondPhase.asked || SecondPhase.joining => true,
      _ => false,
    };
    void leave() {
      ref.read(secondPhoneProvider.notifier).leave();
      Navigator.pop(context);
    }

    return PopScope(
      // It's listening: that's stopped with its own button.
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && now.phase != SecondPhase.on) leave();
      },
      child: asks
          ? _Asks(now, onLeave: leave)
          : AnnotatedRegion(
              value: SystemUiOverlayStyle.light,
              child: Theme(
                data: AppTheme.dark(AppPalette.on(context)),
                child: now.phase == SecondPhase.over ? _Over(now, onLeave: leave) : _Listens(now),
              ),
            ),
    );
  }
}

/// Room for what there's to say, and the buttons always in sight.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.children, required this.buttons});

  final List<Widget> children, buttons;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, room) => SingleChildScrollView(
                padding: readable(context, const EdgeInsets.symmetric(horizontal: 28)),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: room.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [const SizedBox(height: 40), ...children, const SizedBox(height: 16)],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: readable(context, const EdgeInsets.fromLTRB(28, 8, 28, 20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: buttons),
          ),
        ],
      ),
    ),
  );
}

class _Asks extends ConsumerWidget {
  const _Asks(this.now, {required this.onLeave});

  final SecondNow now;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final joins = now.phase == SecondPhase.joining;
    final title = now.room?.title ?? '';
    return _Sheet(
      buttons: [
        if (now.problem case final problem? when problem.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              problem,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.error),
            ),
          ),
        FilledButton(
          onPressed: joins ? null : ref.read(secondPhoneProvider.notifier).join,
          child: Text(joins ? tr('One moment…') : tr('Yes, record from here')),
        ),
        const SizedBox(height: 4),
        TextButton(onPressed: onLeave, child: Text(tr('Open snailog as always'))),
      ],
      children: [
        const Shell(size: 112),
        const SizedBox(height: 28),
        Text(
          tr('Use this phone as the microphone?'),
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Text(
          tr('You’re at your journal on another phone'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
        ),
        if (title.isNotEmpty)
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium,
          ),
        const SizedBox(height: 28),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              spacing: 16,
              children: [
                const _Beside(),
                Expanded(
                  child: Text(
                    tr('Put it 10–15 cm from the paper, with the microphone towards your hands.'),
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A page, and a phone beside it.
class _Beside extends StatelessWidget {
  const _Beside();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Row(
        spacing: 3,
        children: [
          Container(
            width: 44,
            height: 54,
            padding: const EdgeInsets.fromLTRB(7, 11, 7, 0),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: colors.outlineVariant, width: 2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                for (final width in const [26.0, 20.0, 26.0])
                  Container(width: width, height: 2.5, color: colors.primary),
              ],
            ),
          ),
          Icon(Icons.sync_alt_rounded, size: 14, color: colors.primary),
          Container(
            width: 22,
            height: 42,
            decoration: BoxDecoration(
              color: colors.onSurface,
              borderRadius: BorderRadius.circular(5),
            ),
            child: const Center(child: Shell(size: 13)),
          ),
        ],
      ),
    );
  }
}

class _Listens extends ConsumerWidget {
  const _Listens(this.now);

  final SecondNow now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sound = ref.watch(soundRecorderProvider);
    final phone = ref.watch(secondPhoneProvider.notifier);
    final paused = sound.phase == SoundPhase.paused;
    final busy = sound.phase == SoundPhase.starting;
    return _Sheet(
      buttons: [
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.surfaceContainerHighest,
                  foregroundColor: colors.onSurface,
                ),
                onPressed: busy ? null : (paused ? phone.resume : phone.pause),
                child: Text(paused ? tr('Resume') : tr('Pause')),
              ),
            ),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.tertiary,
                  foregroundColor: colors.onTertiary,
                ),
                onPressed: busy ? null : phone.stop,
                icon: const Icon(Icons.stop_rounded),
                label: Text(tr('Stop')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          tr('You can pause it on the main phone too.'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
      children: [
        const ListeningShell(size: 118),
        const SizedBox(height: 40),
        FittedBox(
          child: RecordedTime(
            style: theme.textTheme.displayLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        Text(
          paused ? tr('Recording is paused') : tr('Recording your sound'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(color: soundWave(context)),
        ),
        const SizedBox(height: 26),
        SizedBox(
          height: 44,
          width: double.infinity,
          child: ValueListenableBuilder(
            valueListenable: ref.watch(soundRecorderProvider.notifier).wave,
            builder: (_, wave, _) => CustomPaint(
              painter: WavePainter([
                for (var i = wave.length; i < 56; i++) 0,
                ...wave,
              ], color: paused ? colors.outline : soundWave(context)),
            ),
          ),
        ),
        const SizedBox(height: 26),
        if (sound.problem case final problem?)
          _Says(Icons.error_outline_rounded, problem, color: colors.error),
        now.linked
            ? _Says(Icons.phone_android_rounded, tr('Connected to the main phone'))
            : _Says(Icons.cloud_off_outlined, tr('No connection to the main phone right now')),
        _Says(Icons.check_rounded, tr('Goes on recording without internet')),
      ],
    );
  }
}

class _Says extends StatelessWidget {
  const _Says(this.icon, this.text, {this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      spacing: 14,
      children: [
        Icon(icon, size: 21, color: color ?? soundWave(context)),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: color)),
        ),
      ],
    ),
  );
}

class _Over extends ConsumerWidget {
  const _Over(this.now, {required this.onLeave});

  final SecondNow now;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final passing = ref.watch(passingProvider);
    final left = [
      for (final piece in ref.watch(passingPiecesProvider))
        if (piece.about.id == now.room?.id) piece,
    ];
    final there = left.isEmpty;
    final sent = left.every((piece) => piece.sent);
    final (title, text) = switch (null) {
      _ when now.problem != null => (now.problem!, ''),
      _ when !now.heard => (tr('Nothing was heard'), ''),
      _ when there => (
        tr('It’s on the main phone now'),
        tr('Nothing of it stays on this phone or on our server.'),
      ),
      _ when sent => (
        tr('It’s ready for the main phone'),
        tr('It stays here as well, until the main phone has it.'),
      ),
      _ when passing.stuck => (
        tr('It’s sent once there’s internet'),
        tr('It stays here as well, until the main phone has it.'),
      ),
      _ => (
        tr('Sending it to the main phone'),
        tr('It stays here as well, until the main phone has it.'),
      ),
    };
    final sending = now.heard && !sent && now.problem == null;
    return _Sheet(
      buttons: [
        if (sending && passing.stuck)
          TextButton(
            onPressed: () => unawaited(ref.read(passingProvider.notifier).go()),
            child: Text(tr('Try now')),
          ),
        FilledButton(onPressed: onLeave, child: Text(tr('Done'))),
      ],
      children: [
        const Shell(size: 96),
        const SizedBox(height: 28),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        if (text.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
        if (sending) ...[
          const SizedBox(height: 28),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              minHeight: 8,
              value: passing.stuck ? 0 : passing.sending,
              color: colors.tertiary,
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),
        ],
      ],
    );
  }
}
