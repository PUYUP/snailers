import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/washi.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../modules/presentation/module_scope.dart';
import '../application/feed_providers.dart';
import 'feed_card.dart' show AuthorAvatar;
import '../../../i18n/tr.dart';
import '../../../ui/net_picture.dart';

/// A few makers of this hobby for someone who follows hardly anyone; nothing after that.
class MakersToFollow extends ConsumerStatefulWidget {
  const MakersToFollow({super.key});

  @override
  ConsumerState<MakersToFollow> createState() => _MakersToFollowState();
}

class _MakersToFollowState extends ConsumerState<MakersToFollow>
    with AutomaticKeepAliveClientMixin {
  /// Scrolled away and back, who was followed here is still in the row.
  @override
  bool get wantKeepAlive => true;

  static const _papers = [
    (AppTheme.lilac, Color(0xFFF2937E), WashiPattern.hearts),
    (Color(0xFFCDE6E8), Color(0xFFF5B63F), WashiPattern.zigzag),
    (AppTheme.peach, Color(0xFFA08BE0), WashiPattern.dots),
    (AppTheme.sage, Color(0xFF6FAFB8), WashiPattern.stripes),
  ];

  /// Followed here: they stay in the row, so it doesn't move under the finger.
  final _followed = <String>{};
  final _busy = <String>{};

  Future<void> _toggle(String handle) async {
    final on = !_followed.contains(handle);
    setState(() => _busy.add(handle));
    final done = await runAction(
      context,
      () => ref.read(feedActionsProvider).follow(handle, on: on),
    );
    if (!mounted) return;
    setState(() {
      _busy.remove(handle);
      if (done) on ? _followed.add(handle) : _followed.remove(handle);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final makers = ref.watch(suggestedMakersProvider(ModuleScope.moduleOf(context))).value;
    if (makers == null || makers.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
          child: Semantics(
            header: true,
            child: Text(
              tr('Makers to follow'),
              style: AppTheme.handwritten(
                fontSize: 30,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              for (final (index, maker) in makers.indexed)
                if (maker.handle case final handle?)
                  SizedBox(width: 178, child: _card(context, index, maker, handle)),
            ],
          ),
        ),
      ],
    );
  }

  /// What they did lately: the lives if any, or the new creations.
  static String _lately(SuggestedAuthor maker) => switch ((maker.lives, maker.creations)) {
    (1, _) => tr('Live once this month'),
    (final lives, _) when lives > 1 => tr('Live {lives} times this month', {'lives': lives}),
    (_, 1) => tr('1 new page this month'),
    (_, final pages) => tr('{pages} new pages this month', {'pages': pages}),
  };

  Widget _card(BuildContext context, int index, SuggestedAuthor maker, String handle) {
    final (paper, tape, pattern) = _papers[index % _papers.length];
    final following = _followed.contains(handle);
    final words = _lately(maker);
    final onPressed = _busy.contains(handle) ? null : () => _toggle(handle);
    final text = Theme.of(context).textTheme;
    return TapedPaper(
      key: ValueKey('maker-$handle'),
      color: paper,
      tape: tape,
      pattern: pattern,
      tapeAt: Alignment(index.isEven ? 0 : 0.3, 0),
      tilt: index.isEven ? -0.9 : 0.8,
      label: '${maker.name}. $words',
      holdsButton: true,
      onTap: () => context.push(Routes.author(handle)),
      child: Theme(
        data: AppTheme.onPaper(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        // Always a row of the same height: one photo is a wide one.
                        for (final (i, url) in maker.photos.take(2).indexed)
                          Expanded(
                            child: AspectRatio(
                              aspectRatio: maker.photos.length == 1 ? 154 / 74 : 1,
                              child: Transform.rotate(
                                angle: i.isEven ? -0.03 : 0.04,
                                child: _Print(url),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      spacing: 8,
                      children: [
                        AuthorAvatar(name: maker.name, url: maker.avatar),
                        Expanded(
                          child: Text(
                            maker.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleMedium?.copyWith(
                              color: AppTheme.ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        words,
                        style: text.bodySmall?.copyWith(
                          color: AppTheme.ink.withValues(alpha: 0.76),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (following)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                    foregroundColor: AppTheme.ink,
                  ),
                  onPressed: onPressed,
                  child: Text(tr('Following')),
                )
              else
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  onPressed: onPressed,
                  child: Text(tr('Follow')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Print extends StatelessWidget {
  const _Print(this.url);

  final String url;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(6),
      boxShadow: paperShadow,
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(4),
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
  );
}
