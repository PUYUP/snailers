import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../i18n/tr.dart';
import '../../ui/say.dart';
import '../../ui/surely.dart';
import '../collection/application/collection_providers.dart' show itemProvider;
import '../collection/presentation/collection_widgets.dart';
import '../feed/application/feed_providers.dart' show feedItemProvider;
import '../live/application/live_providers.dart' show liveSessionProvider;
import 'choose_people.dart';
import 'people_providers.dart';
import 'person_tile.dart';

/// Who something of mine is for, while it's there: who asks is let in or not, people are added
/// and taken off, and each of it counts at once.
class GuestsView extends ConsumerStatefulWidget {
  const GuestsView({required this.item, this.name = '', super.key});

  final String item;

  /// What it's called, for the list of what still has to be sent.
  final String name;

  @override
  ConsumerState<GuestsView> createState() => _GuestsViewState();
}

class _GuestsViewState extends ConsumerState<GuestsView> {
  Future<bool> _do({
    List<Author> add = const [],
    List<Author> takeOff = const [],
    bool everyone = false,
  }) => runAction(
    context,
    () => ref
        .read(peopleActionsProvider)
        .choose(widget.item, name: widget.name, add: add, takeOff: takeOff, everyone: everyone),
  );

  Future<void> _add(List<Author> people) async {
    if (people.isEmpty) return;
    await _do(add: people);
  }

  Future<void> _refuse(Author person) async {
    final tell = voiceOf(context);
    if (await _do(takeOff: [person])) {
      tell(tr('{name} isn’t let in. You can still add them yourself.', {'name': person.name}));
    }
  }

  Future<void> _takeOff(Author person) async {
    final sure = await surely(
      context,
      title: tr('Take {name} off?', {'name': person.name}),
      action: tr('Take off'),
      points: [
        (
          Icons.visibility_off_outlined,
          tr('They can’t see it any more, also if they’re watching now.'),
        ),
        (Icons.person_add_alt_outlined, tr('You can add them again later.')),
      ],
    );
    if (sure && mounted) await _do(takeOff: [person]);
  }

  @override
  Widget build(BuildContext context) {
    final guests = ref.watch(guestsProvider(widget.item));
    return AsyncSection(
      value: guests,
      onRetry: () => ref.invalidate(guestsProvider(widget.item)),
      builder: (now) => PeoplePicker(
        chosen: now.letIn,
        asking: now.asking,
        askingCount: now.askingCount,
        onAdd: (people) => unawaited(_add(people)),
        onTakeOff: (person) => unawaited(_takeOff(person)),
        onRefuse: (person) => unawaited(_refuse(person)),
        onEveryone: () => unawaited(_do(everyone: true)),
      ),
    );
  }
}

/// "Copy link", where it's wanted most: everybody with it can ask to come in.
class CopyLink extends StatefulWidget {
  const CopyLink(this.url, {super.key});

  final String url;

  @override
  State<CopyLink> createState() => _CopyLinkState();
}

class _CopyLinkState extends State<CopyLink> {
  Future<void> _copy() async {
    final tell = voiceOf(context);
    await Clipboard.setData(ClipboardData(text: widget.url));
    tell(tr('Link copied'));
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _copy,
    icon: const Icon(Icons.copy_rounded, size: 17),
    label: Text(tr('Copy link')),
  );
}

/// The same over the stage, which goes on behind it.
class GuestsSheet extends ConsumerWidget {
  const GuestsSheet({required this.item, this.session, this.name = '', this.url, super.key});

  final String item;

  /// While it's live: who asks then shows here as they come.
  final String? session;
  final String name;
  final String? url;

  static Future<void> open(
    BuildContext context, {
    required String item,
    String? session,
    String name = '',
    String? url,
  }) => TallSheet.open<void>(
    context,
    (_) => GuestsSheet(item: item, session: session, name: name, url: url),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (session case final session?) {
      ref.listen(liveSessionProvider(session).select((now) => now.value?.asking), (before, now) {
        if (now != null && before != now) ref.invalidate(guestsProvider(item));
      });
    }
    return TallSheet(
      title: tr('Chosen people'),
      action: switch (url) {
        null => null,
        final url => CopyLink(url),
      },
      child: GuestsView(item: item, name: name),
    );
  }
}

/// A page of its own, for who comes from a notice.
class GuestsPage extends ConsumerWidget {
  const GuestsPage({required this.item, super.key});

  final String item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A page of a digital journal isn't among what I made on paper.
    final (name, url) = switch (ref.watch(itemProvider(item))) {
      AsyncValue(:final value?) => (value.name, value.shareUrl),
      AsyncError() => switch (ref.watch(feedItemProvider(item)).value) {
        final shown? => (shown.name, shown.shareUrl),
        null => ('', null),
      },
      _ => ('', null),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Chosen people')),
        actions: [if (url != null) CopyLink(url), const SizedBox(width: 8)],
      ),
      body: GuestsView(item: item, name: name),
    );
  }
}

/// Under the choice of who sees it: who the chosen people are, to open and change.
class ChosenPeople extends ConsumerWidget {
  /// For something that isn't there yet.
  const ChosenPeople({
    required List<Author> this.people,
    required ValueChanged<List<Author>> this.onChanged,
    super.key,
  }) : item = null,
       session = null,
       name = '',
       url = null;

  const ChosenPeople.of(String this.item, {this.session, this.name = '', this.url, super.key})
    : people = null,
      onChanged = null;

  final List<Author>? people;
  final ValueChanged<List<Author>>? onChanged;
  final String? item;
  final String? session;
  final String name;
  final String? url;

  Future<void> _open(BuildContext context) async {
    FocusScope.of(context).unfocus();
    if (item case final item?) {
      return GuestsSheet.open(context, item: item, session: session, name: name, url: url);
    }
    final chosen = await ChooseSheet.open(context, people!);
    if (chosen != null) onChanged!(chosen);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final guests = switch (item) {
      null => null,
      final item => ref.watch(guestsProvider(item)).value,
    };
    final chosen = people ?? guests?.letIn ?? const <Author>[];
    final asking = guests?.askingCount ?? 0;
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('chosen-people'),
        onTap: () => unawaited(_open(context)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                if (chosen.isEmpty)
                  Icon(Icons.person_add_alt_outlined, color: theme.colorScheme.primary)
                else
                  Faces(chosen, count: chosen.length),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        chosen.isEmpty ? tr('Choose people') : peopleCount(chosen.length),
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (asking > 0)
                        Text(
                          tr('Would like to come in: {count}', {'count': asking}),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
