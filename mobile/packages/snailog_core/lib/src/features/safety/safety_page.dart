import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../ui/controls.dart';
import '../../ui/responsive.dart';
import '../../ui/search_box.dart';
import '../collection/presentation/collection_widgets.dart';
import '../feed/application/feed_providers.dart' show feedActionsProvider;
import '../feed/presentation/feed_card.dart' show AuthorAvatar, timeAgo;
import '../feed/presentation/activity_list.dart' show PagedCards;
import 'report_sheet.dart';
import 'safety_providers.dart';
import '../../i18n/tr.dart';

/// Who I blocked, to let them back; and what I reported, with what came of it.
class SafetyPage extends ConsumerStatefulWidget {
  const SafetyPage({super.key});

  @override
  ConsumerState<SafetyPage> createState() => _SafetyPageState();
}

class _SafetyPageState extends ConsumerState<SafetyPage> {
  bool _reports = false;
  String _search = '';

  /// From here on somebody is easier to find by name.
  static const _many = 12;

  @override
  Widget build(BuildContext context) {
    final everyone = ref.watch(blockedProvider(''));
    final blocked = _search.isEmpty ? everyone : ref.watch(blockedProvider(_search));
    final header = [
      ReadableWidth(
        max: readableRow,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: FilterTabs(
            labels: [tr('Blocked'), tr('Reported')],
            selected: _reports ? 1 : 0,
            onSelected: (index) => setState(() => _reports = index == 1),
          ),
        ),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Blocked and reported'))),
      body: _reports
          ? PagedCards<SentReport>(
              key: const ValueKey('reported'),
              page: ref.watch(sentReportsProvider),
              header: header,
              emptyTitle: tr('Nothing reported'),
              emptyBody: tr('What you report shows here, with what the moderators decided.'),
              onRefresh: () => ref.read(sentReportsProvider.notifier).startOver(),
              onRetry: () => ref.invalidate(sentReportsProvider),
              onLoadMore: () => ref.read(sentReportsProvider.notifier).loadMore(),
              card: (_, report) => _ReportTile(report),
            )
          : PagedCards<Author>(
              key: const ValueKey('blocked'),
              page: blocked,
              header: [
                ...header,
                if (_search.isNotEmpty || (everyone.value?.items.length ?? 0) >= _many)
                  ReadableWidth(
                    max: readableRow,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: SearchBox(
                        hint: tr('Search'),
                        onChanged: (text) => setState(() => _search = text),
                      ),
                    ),
                  ),
              ],
              emptyTitle: _search.isEmpty ? tr('Nobody blocked') : tr('Nothing matches'),
              emptyBody: _search.isEmpty
                  ? tr('Block someone from the ••• on their page or next to what they made.')
                  : tr('Try other words.'),
              onRefresh: () => ref.read(blockedProvider(_search).notifier).startOver(),
              onRetry: () => ref.invalidate(blockedProvider(_search)),
              onLoadMore: () => ref.read(blockedProvider(_search).notifier).loadMore(),
              card: (_, author) => _BlockedTile(author, key: ValueKey(author.handle)),
            ),
    );
  }
}

class _BlockedTile extends ConsumerStatefulWidget {
  const _BlockedTile(this.author, {super.key});

  final Author author;

  @override
  ConsumerState<_BlockedTile> createState() => _BlockedTileState();
}

class _BlockedTileState extends ConsumerState<_BlockedTile> {
  bool _busy = false;

  Future<void> _unblock(String handle) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final done = await runAction(context, () => ref.read(feedActionsProvider).unblock(handle));
    if (done) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('@{handle} is unblocked', {'handle': handle}))),
      );
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final author = widget.author;
    final handle = author.handle;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: AuthorAvatar(name: author.name, url: author.avatar, size: 44),
      title: Text(author.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: handle == null ? null : Text('@$handle'),
      trailing: OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(96, 44)),
        onPressed: _busy || handle == null ? null : () => _unblock(handle),
        child: Text(tr('Unblock')),
      ),
    );
  }
}

class _ReportTile extends StatelessWidget {
  const _ReportTile(this.report);

  final SentReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final (icon, what) = switch (report.about) {
      ReportAboutEnum.person => (Icons.person_outline_rounded, null),
      ReportAboutEnum.material => (Icons.layers_outlined, tr('Material')),
      ReportAboutEnum.tool => (Icons.handyman_outlined, tr('Tool')),
      ReportAboutEnum.page => (Icons.draw_outlined, tr('Digital journal')),
      ReportAboutEnum.made => (Icons.content_cut_rounded, tr('Handmade')),
      ReportAboutEnum.comment => (Icons.chat_bubble_outline_rounded, tr('Comment')),
      _ => (Icons.auto_awesome_mosaic_outlined, tr('Paper journal')),
    };
    final (state, stands) = switch (report.state) {
      ReportStateEnum.removed => (tr('Removed'), true),
      ReportStateEnum.kept => (tr('Within the rules'), false),
      _ => (tr('In review'), false),
    };
    final whose = [
      ?what,
      if (report.handle case final handle?)
        what == null ? '@$handle' : tr('by @{handle}', {'handle': handle}),
    ].join(' ');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: CircleAvatar(
        radius: 22,
        backgroundColor: colors.surfaceContainerLow,
        child: Icon(icon, size: 22, color: colors.onSurfaceVariant),
      ),
      title: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(report.subject, maxLines: 1, overflow: TextOverflow.ellipsis)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: stands ? colors.secondaryContainer : colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              state,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      subtitle: Text(
        [
          if (whose.isNotEmpty) '$whose · ${timeAgo(context, report.createdAt)}',
          reasonWords(report.reason, said: report.about == ReportAboutEnum.comment),
          if (report.note.isNotEmpty) '“${report.note}”',
        ].join('\n'),
        style: muted,
      ),
    );
  }
}
