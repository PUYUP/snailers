import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../i18n/tr.dart';
import '../../../ui/brand.dart';
import '../../../ui/packs/pack.dart';
import '../../../ui/responsive.dart';
import '../application/live_outbox.dart';

/// How far the ending of a session is.
typedef Finishing = ({
  /// Or kept as a draft.
  bool publish,

  /// For its maker only: nothing is published then.
  bool private,

  /// Sound or video was being recorded, and isn't any more.
  bool recorded,

  /// How many moments still had to be sent when it began; null while the recording is put away.
  int? moments,
});

/// In place of the stage from the moment it's over: nothing is recorded any more, and what's
/// still on this phone goes to the server. That can take a while, so it says how far it is.
class FinishingView extends ConsumerStatefulWidget {
  const FinishingView({
    required this.sessionId,
    required this.name,
    required this.now,
    required this.onLater,
    super.key,
  });

  final String sessionId;
  final String name;
  final Finishing now;

  /// They don't want to wait for it; null when it can't go on without them.
  final VoidCallback? onLater;

  @override
  ConsumerState<FinishingView> createState() => _FinishingViewState();
}

class _FinishingViewState extends ConsumerState<FinishingView> {
  /// It never goes back.
  double _furthest = 0;

  @override
  Widget build(BuildContext context) {
    final Finishing(:publish, :private, :recorded, :moments) = widget.now;
    final left = ref.watch(
      liveOutboxProvider.select(
        (now) => now.waiting.where((moment) => moment.sessionId == widget.sessionId).length,
      ),
    );
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final sends = moments != null && left > 0;
    return Scaffold(
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          // Its room is kept: nothing jumps when there's nothing to leave any more.
          child: Visibility.maintain(
            visible: sends && widget.onLater != null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                FilledButton.tonal(onPressed: widget.onLater, child: Text(tr('Don’t wait for it'))),
                Text(
                  tr('The rest is sent by itself, also later.'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: PackGround(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: readable(context, const EdgeInsets.all(32)),
              child: Column(
                children: [
                  const Shell(size: 76),
                  const SizedBox(height: 18),
                  Text(
                    !publish
                        ? tr('Keeping it as a draft')
                        : private
                        ? tr('Keeping your creation')
                        : tr('Publishing your creation'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  if (widget.name.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(widget.name, textAlign: TextAlign.center, style: quiet),
                  ],
                  const SizedBox(height: 28),
                  ValueListenableBuilder(
                    valueListenable: ref.watch(liveOutboxProvider.notifier).sending,
                    builder: (context, sending, _) => _bar(theme, quiet, sends, left, sending),
                  ),
                  if (recorded) ...[
                    const SizedBox(height: 28),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 10,
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 22,
                          color: theme.colorScheme.primary,
                        ),
                        Flexible(
                          child: Text(
                            tr('Recording has stopped. It’s kept on this phone.'),
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bar(ThemeData theme, TextStyle? quiet, bool sends, int left, double sending) {
    final all = math.max(widget.now.moments ?? 0, left);
    // Ending it comes after them, as one more.
    if (sends) _furthest = math.max(_furthest, (all - left + sending) / (all + 1));
    if (!sends && all > 0) _furthest = math.max(_furthest, all / (all + 1));
    final done = all == 0 ? null : _furthest;
    return Column(
      children: [
        if (done != null) ...[
          Text(
            '${(done * 100).floor()}%',
            style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
        ],
        LinearProgressIndicator(value: done, minHeight: 8, borderRadius: BorderRadius.circular(6)),
        const SizedBox(height: 12),
        Text(
          sends
              ? tr('{sent} of {count} moments sent', {'sent': all - left, 'count': all})
              : tr('Almost done…'),
          textAlign: TextAlign.center,
          style: quiet,
        ),
      ],
    );
  }
}
