import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/preferences.dart';
import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../home/home_order.dart' show hasDigitalProvider;
import '../welcome/digital_scene.dart';

/// Whether there's news to tell on this device: once after an update, to who used the app
/// before it. Someone new has the welcome story, which tells of it too.
class News extends Notifier<bool> {
  static const key = 'news_told';

  /// One higher whenever there's something new to tell; then change what [WhatsNewSheet] says.
  static const latest = 1;

  @override
  bool build() => false;

  /// Someone is signed in: they still were when the app was opened, or they did it just now.
  void signedIn({required bool already}) {
    final preferences = ref.read(preferencesProvider);
    if (preferences == null || !ref.read(hasDigitalProvider)) return;
    if ((preferences.getInt(key) ?? 0) >= latest) return;
    already ? state = true : told();
  }

  void told() {
    ref.read(preferencesProvider)?.setInt(key, latest);
    state = false;
  }
}

final newsProvider = NotifierProvider<News, bool>(News.new);

/// Tells the news over [child], as soon as that's the page to be seen.
class TellsNews extends ConsumerStatefulWidget {
  const TellsNews({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<TellsNews> createState() => _TellsNewsState();
}

class _TellsNewsState extends ConsumerState<TellsNews> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(newsProvider, (_, news) {
      if (news) WidgetsBinding.instance.addPostFrameCallback((_) => _tell());
    }, fireImmediately: true);
  }

  void _tell() {
    // Someone who came by a link is reading something else: the next time.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (!ref.read(newsProvider)) return;
    ref.read(newsProvider.notifier).told();
    unawaited(_show());
  }

  Future<void> _show() async {
    final tries = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const WhatsNewSheet(),
    );
    if ((tries ?? false) && mounted) unawaited(context.push(Routes.canvas));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class WhatsNewSheet extends StatelessWidget {
  const WhatsNewSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final all = [
      (
        Icons.auto_awesome_outlined,
        tr('Washi, stickers, photos and ink: a digital journal, for anywhere.'),
      ),
      (
        Icons.event_note_outlined,
        tr('A planner for the day, week, month or year: type, or write on the lines by hand.'),
      ),
      (
        Icons.content_cut_rounded,
        tr(
          'Turn your photos into stickers, postage stamps, washi and paper, or cut a piece right out.',
        ),
      ),
      (Icons.history_rounded, tr('Let a page come back in a year, and write yourself an answer.')),
      (Icons.movie_outlined, tr('Watch a page being made again, and share it as a video.')),
      (Icons.tag_rounded, tr('Follow hashtags, and join the challenge of the week.')),
      (
        Icons.mic_none_rounded,
        tr('Record the sound of your pen and paper, or a video, and play it back later.'),
      ),
    ];
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Column(
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      // Smaller on a small phone: it's about the words.
                      height: math.min(220, MediaQuery.sizeOf(context).height * .19),
                      child: const FittedBox(
                        child: SizedBox(width: 260, height: 330, child: DigitalScene()),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Semantics(
                    header: true,
                    child: Text(
                      tr('New: a journal without paper'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final (icon, words) in all)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 14,
                        children: [
                          Icon(icon, color: colors.primary),
                          Expanded(child: Text(words, style: theme.textTheme.bodyLarge)),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    tr('Your paper journal is still there, just as you left it.'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('Open the digital journal')),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('Later')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
