import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../auth/presentation/auth_ui.dart' show PrimaryButton;
import '../collection/presentation/collection_widgets.dart' show runAction;
import '../feed/application/feed_providers.dart' show feedActionsProvider;
import '../../i18n/tr.dart';

typedef SendReport = Future<void> Function(ReportReasonEnum reason, String note);

/// Something that's said can't be marked: [said] has other words for the first of them.
List<(ReportReasonEnum, String)> _reasons({bool said = false}) => [
  (
    ReportReasonEnum.unmarkedSensitive,
    said ? tr('Nudity, violence or something shocking') : tr('Sensitive, but not marked as such'),
  ),
  (ReportReasonEnum.spam, tr('Spam or advertising')),
  (ReportReasonEnum.harassment, tr('Harassment or hate')),
  (ReportReasonEnum.stolen, tr('Someone else’s work')),
  (ReportReasonEnum.impersonation, tr('Pretends to be someone else')),
  (ReportReasonEnum.childSafety, tr('Harms or endangers a child')),
  (ReportReasonEnum.other, tr('Something else')),
];

/// Only for what someone made, only for who they are, and not for what they say.
const _ofThings = [ReportReasonEnum.unmarkedSensitive, ReportReasonEnum.stolen];
const _ofPeople = [ReportReasonEnum.impersonation];
const _notSaid = [ReportReasonEnum.impersonation, ReportReasonEnum.stolen];

/// [reason] in words, for a comment ([said]) or something else.
String reasonWords(ReportReasonEnum reason, {bool said = false}) =>
    _reasons(said: said).where((entry) => entry.$1 == reason).firstOrNull?.$2 ??
    tr('Something else');

/// Why something, someone ([person]) or a comment ([said]) shouldn't be here.
class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({required this.send, this.person = false, this.said = false, super.key});

  final SendReport send;
  final bool person;
  final bool said;

  /// Whether it was sent.
  static Future<bool> open(
    BuildContext context, {
    required SendReport send,
    bool person = false,
    bool said = false,
  }) async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ReportSheet(send: send, person: person, said: said),
    );
    return sent ?? false;
  }

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  ReportReasonEnum? _reason;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _busy) return;
    setState(() => _busy = true);
    final ok = await runAction(context, () => widget.send(reason, _note.text.trim()));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('Thanks. Moderators will take a look.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final others = widget.person
        ? _ofThings
        : widget.said
        ? _notSaid
        : _ofPeople;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.person ? tr('Report this person') : tr('Report'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              widget.person
                  ? tr('They won’t know it was you. Block them too if you don’t want to see them.')
                  : tr('You won’t see it anymore, and they won’t know it was you.'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            for (final (reason, label) in _reasons(said: widget.said))
              if (!others.contains(reason))
                ListTile(
                  title: Text(label),
                  trailing: reason == _reason ? const Icon(Icons.check, size: 20) : null,
                  onTap: () => setState(() => _reason = reason),
                ),
            const SizedBox(height: 8),
            TextField(
              controller: _note,
              decoration: InputDecoration(labelText: tr('Details (optional)')),
              maxLength: 1000,
              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
              maxLines: null,
            ),
            const SizedBox(height: 28),
            PrimaryButton(
              label: tr('Send report'),
              busy: _busy,
              onPressed: _reason == null ? null : _send,
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks first; whether they're blocked now.
Future<bool> confirmBlock(BuildContext context, WidgetRef ref, String handle) async {
  final actions = ref.read(feedActionsProvider);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Block @{handle}?', {'handle': handle})),
      content: Text(
        tr(
          'You won’t see each other’s creations, comments or drawers. You can unblock them in Account, Blocked and reported.',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Block'))),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  return runAction(context, () => actions.block(handle));
}

/// "More" on something of someone's, or on their page ([person]): report it, block them.
class SafetyMenu extends ConsumerWidget {
  const SafetyMenu({
    required this.handle,
    required this.report,
    this.person = false,
    this.onHide,
    this.onGone,
    this.color,
    super.key,
  });

  /// Whose it is; without one they can't be blocked.
  final String? handle;
  final SendReport report;
  final bool person;

  /// Adds "Not interested".
  final Future<void> Function()? onHide;

  /// They're blocked, or the thing is reported: it's not to be seen anymore.
  final VoidCallback? onGone;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
    tooltip: tr('More options'),
    icon: Icon(Icons.more_horiz, size: 20, color: color),
    onSelected: (choice) async {
      final bool gone;
      switch (choice) {
        case 'hide':
          gone = await runAction(context, onHide!);
        case 'report':
          final sent = await ReportSheet.open(context, send: report, person: person);
          gone = sent && !person;
        default:
          gone = await confirmBlock(context, ref, handle!);
      }
      if (gone && context.mounted) onGone?.call();
    },
    itemBuilder: (_) => [
      if (onHide != null) PopupMenuItem(value: 'hide', child: Text(tr('Not interested'))),
      PopupMenuItem(value: 'report', child: Text(tr('Report…'))),
      if (handle case final handle?)
        PopupMenuItem(value: 'block', child: Text(tr('Block @{handle}', {'handle': handle}))),
    ],
  );
}
