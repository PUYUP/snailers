import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import 'first_steps.dart';
import 'home_order.dart';

/// Asked of a new member before anything else: a journal on paper or a digital one? Both as
/// large. The card of the one they choose goes on top of the other; for paper the first
/// steps come, for digital their first page.
class StartPaper extends ConsumerWidget {
  const StartPaper({required this.onOpen, super.key});

  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = ref.read(firstStepsProvider.notifier);
    final order = ref.read(homeOrderProvider.notifier);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: TapedSheet(
        color: AppTheme.print,
        tape: const Color(0xFF8DB36B),
        pattern: WashiPattern.hearts,
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
        child: Theme(
          data: AppTheme.onPaper(context),
          child: Builder(
            builder: (context) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Where do you want to start?'),
                        style: AppTheme.handwritten(
                          fontSize: 27,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const ExcludeSemantics(child: Snail(width: 48)),
                  ],
                ),
                const SizedBox(height: 14),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Expanded(
                        child: _Way(
                          color: AppTheme.peach,
                          icon: Icons.edit_note_rounded,
                          title: tr('Paper journal'),
                          text: tr('What you make on paper'),
                          onTap: () {
                            order.putFirst(HomeCard.paper, HomeCard.digital);
                            steps.start();
                          },
                        ),
                      ),
                      Expanded(
                        child: _Way(
                          color: AppTheme.sage,
                          icon: Icons.auto_stories_outlined,
                          title: tr('Digital journal'),
                          text: tr('Decorate a page by hand'),
                          onTap: () {
                            order.putFirst(HomeCard.digital, HomeCard.paper);
                            // Those steps are about paper.
                            steps.finish();
                            onOpen(Routes.canvasNew());
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  tr('You can always do both.'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Way extends StatelessWidget {
  const _Way({
    required this.color,
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '$title, $text',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
            child: Column(
              children: [
                Icon(icon, size: 40, color: AppTheme.ink),
                const SizedBox(height: 10),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: theme.bodySmall?.copyWith(color: AppTheme.ink.withValues(alpha: 0.72)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
