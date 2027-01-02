import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../i18n/tr.dart';
import '../../ui/list_end.dart';
import '../../ui/limits.dart';
import '../../ui/responsive.dart';
import '../../ui/say.dart';
import '../../ui/search_box.dart';
import '../../ui/surely.dart';
import '../collection/presentation/collection_widgets.dart';
import 'people_providers.dart';
import 'person_tile.dart';

/// Who's chosen and who else there is: by name, a whole group at once, or from those I know.
/// Where the choice is kept is up to who shows this.
class PeoplePicker extends ConsumerStatefulWidget {
  const PeoplePicker({
    required this.chosen,
    required this.onAdd,
    required this.onTakeOff,
    this.asking = const [],
    this.askingCount = 0,
    this.onRefuse,
    this.onEveryone,
    this.groups = true,
    this.top = const [],
    super.key,
  });

  final List<Author> chosen;
  final void Function(List<Author> people) onAdd;
  final void Function(Author person) onTakeOff;

  /// Who'd like to be: the first of [askingCount].
  final List<Author> asking;
  final int askingCount;
  final void Function(Author person)? onRefuse;
  final VoidCallback? onEveryone;

  /// Not among the people of a group.
  final bool groups;

  /// Above all of it, as long as nothing is searched for.
  final List<Widget> top;

  @override
  ConsumerState<PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends ConsumerState<PeoplePicker> {
  String _words = '';
  bool _allGroups = false;

  static const _fewGroups = 3;

  Set<String> get _in => {...handlesOf(widget.chosen)};

  Widget _title(String text, {Widget? action}) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 12, 4),
    // What doesn't fit beside it goes under it.
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          header: true,
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        ?action,
      ],
    ),
  );

  Widget _toggle(Author person, {required bool chosen}) => IconButton(
    key: ValueKey('choose-${person.handle}'),
    tooltip: chosen ? tr('Take off') : tr('Add'),
    isSelected: chosen,
    style: IconButton.styleFrom(
      minimumSize: const Size.square(44),
      backgroundColor: chosen
          ? Theme.of(context).colorScheme.tertiary
          : Theme.of(context).colorScheme.surfaceContainerLow,
      foregroundColor: chosen
          ? Theme.of(context).colorScheme.onTertiary
          : Theme.of(context).colorScheme.onSurface,
    ),
    onPressed: () => _turn(person, chosen: chosen),
    icon: Icon(chosen ? Icons.check_rounded : Icons.add_rounded),
  );

  void _turn(Author person, {required bool chosen}) =>
      chosen ? widget.onTakeOff(person) : widget.onAdd([person]);

  @override
  Widget build(BuildContext context) {
    final sides = readable(context, EdgeInsets.zero, max: readableRow);
    final bottom = MediaQuery.viewInsetsOf(context).bottom + 24;
    return Column(
      children: [
        Padding(
          padding: sides.copyWith(
            top: 4,
            bottom: 4,
            left: sides.left + 20,
            right: sides.right + 20,
          ),
          child: SearchBox(
            fieldKey: const Key('find-people'),
            hint: tr('Name or @username'),
            onChanged: (words) => setState(() => _words = words),
          ),
        ),
        Expanded(
          child: _words.isEmpty
              ? CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: sides,
                      sliver: SliverList.list(
                        children: [
                          ...widget.top,
                          ..._asking(),
                          if (widget.groups) ..._groups(),
                          _title(
                            widget.chosen.isEmpty
                                ? tr('Nobody chosen yet')
                                : tr('Chosen: {count}', {'count': widget.chosen.length}),
                            action: widget.groups && widget.chosen.length > 1
                                ? TextButton.icon(
                                    onPressed: () => CircleSheet.save(context, widget.chosen),
                                    icon: const Icon(Icons.groups_outlined, size: 20),
                                    label: Text(tr('Save as a group')),
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                    SliverPadding(
                      padding: sides,
                      sliver: SliverList.builder(
                        itemCount: widget.chosen.length,
                        itemBuilder: (_, index) {
                          final person = widget.chosen[index];
                          return PersonTile(
                            person,
                            key: ValueKey('in ${person.handle}'),
                            trailing: IconButton(
                              key: ValueKey('off-${person.handle}'),
                              tooltip: tr('Take off'),
                              onPressed: () => widget.onTakeOff(person),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          );
                        },
                      ),
                    ),
                    ..._found('', title: tr('People you know'), sides: sides, bottom: bottom),
                  ],
                )
              : CustomScrollView(
                  key: ValueKey(_words),
                  slivers: _found(_words, sides: sides, bottom: bottom),
                ),
        ),
      ],
    );
  }

  List<Widget> _asking() {
    if (widget.asking.isEmpty) return const [];
    return [
      _title(
        tr('Would like to come in: {count}', {'count': widget.askingCount}),
        action: widget.askingCount > 1 && widget.onEveryone != null
            ? TextButton(onPressed: widget.onEveryone, child: Text(tr('Let everyone in')))
            : null,
      ),
      for (final person in widget.asking)
        PersonTile(
          person,
          key: ValueKey('asks ${person.handle}'),
          button: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              IconButton(
                key: ValueKey('no-${person.handle}'),
                tooltip: tr('Don’t let in'),
                onPressed: () => widget.onRefuse?.call(person),
                icon: const Icon(Icons.close_rounded),
              ),
              FilledButton(
                key: ValueKey('yes-${person.handle}'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: () => widget.onAdd([person]),
                child: Text(tr('Let in')),
              ),
            ],
          ),
        ),
    ];
  }

  Future<void> _addGroup(Circle circle) async {
    Circle? all;
    final done = await runAction(context, () async {
      all = circle.count <= circle.people.length
          ? circle
          : await ref.read(circleProvider(circle.id).future);
    });
    if (!done || !mounted) return;
    final there = _in;
    widget.onAdd([
      for (final one in all!.people)
        if (!there.contains(one.handle)) one.author,
    ]);
  }

  List<Widget> _groups() {
    final circles = ref.watch(circlesProvider).value ?? const <Circle>[];
    if (circles.isEmpty) return const [];
    final there = _in;
    return [
      _title(
        tr('Your groups'),
        action: circles.length > _fewGroups && !_allGroups
            ? TextButton(
                onPressed: () => setState(() => _allGroups = true),
                child: Text(tr('See all ({count})', {'count': circles.length})),
              )
            : null,
      ),
      for (final circle in _allGroups ? circles : circles.take(_fewGroups))
        Builder(
          builder: (context) {
            // Of a large one only the first few are known here.
            final every =
                circle.count > 0 &&
                circle.count <= circle.people.length &&
                circle.people.every((one) => there.contains(one.handle));
            return ButtonTile(
              key: ValueKey('group ${circle.id}'),
              leading: circle.people.isEmpty
                  ? const SizedBox(width: 44, child: Icon(Icons.groups_outlined))
                  : Faces(
                      [for (final one in circle.people) one.author],
                      count: circle.count,
                      most: 3,
                    ),
              title: circle.name,
              subtitle: peopleCount(circle.count),
              onTap: () => CircleSheet.change(context, circle),
              button: FilledButton.tonal(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: every || circle.count == 0 ? null : () => unawaited(_addGroup(circle)),
                child: Text(every ? tr('All in') : tr('Add all')),
              ),
            );
          },
        ),
    ];
  }

  /// People by [words]; without, those I know who aren't chosen yet.
  List<Widget> _found(
    String words, {
    required EdgeInsets sides,
    required double bottom,
    String? title,
  }) {
    final provider = peopleProvider(words);
    final page = ref.watch(provider);
    final there = _in;
    final asking = {...handlesOf(widget.asking)};
    return switch (page) {
      AsyncValue(:final value?) => () {
        final rows = [
          for (final one in value.items)
            if (words.isNotEmpty || !there.contains(one.handle) && !asking.contains(one.handle))
              one,
        ];
        void more() => ref.read(provider.notifier).loadMore();
        if (rows.isEmpty && !value.hasMore) {
          return [
            SliverToBoxAdapter(
              child: words.isEmpty
                  ? SizedBox(height: bottom)
                  : QuietMessage(title: tr('Nothing matches'), body: _whoIsFound),
            ),
          ];
        }
        return [
          if (title != null)
            SliverPadding(
              padding: sides,
              sliver: SliverToBoxAdapter(child: _title(title)),
            ),
          SliverPadding(
            padding: sides.copyWith(bottom: bottom),
            sliver: SliverList.builder(
              itemCount: rows.length + 1,
              itemBuilder: (_, index) {
                if (index == rows.length) return ListEnd(page: value, onMore: more);
                nearEnd(value, index + value.items.length - rows.length, more);
                final person = rows[index], chosen = there.contains(person.handle);
                return PersonTile(
                  person.author,
                  key: ValueKey('found ${person.handle}'),
                  note: followWords(person),
                  onTap: () => _turn(person.author, chosen: chosen),
                  trailing: _toggle(person.author, chosen: chosen),
                );
              },
            ),
          ),
        ];
      }(),
      _ => [
        SliverToBoxAdapter(
          child: AsyncSection(
            value: page,
            onRetry: () => ref.invalidate(provider),
            builder: (_) => const SizedBox.shrink(),
          ),
        ),
      ],
    };
  }
}

/// Why somebody may not be found.
String get _whoIsFound =>
    tr('Who never shared anything with everyone is only found by their whole @username.');

String? followWords(Person person) => switch ((person.isFollowing, person.followsMe)) {
  (true, true) => tr('You follow each other'),
  (true, _) => tr('Following'),
  (_, true) => tr('Follows you'),
  _ => null,
};

/// A sheet as high as the screen nearly is, with a list that scrolls in it.
class TallSheet extends StatelessWidget {
  const TallSheet({required this.title, required this.child, this.action, this.button, super.key});

  final String title;
  final Widget? action;
  final Widget child;
  final Widget? button;

  static Future<T?> open<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: builder,
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.9,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
          child: Row(
            children: [
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
              ?action,
            ],
          ),
        ),
        Expanded(child: child),
        // A keyboard takes its room.
        if (button case final button? when MediaQuery.viewInsetsOf(context).bottom == 0)
          SafeArea(
            top: false,
            child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), child: button),
          ),
      ],
    ),
  );
}

/// Choosing people for something that isn't there yet: closes with who was chosen.
class ChooseSheet extends StatefulWidget {
  const ChooseSheet({required this.chosen, super.key});

  final List<Author> chosen;

  static Future<List<Author>?> open(BuildContext context, List<Author> chosen) =>
      TallSheet.open<List<Author>>(context, (_) => ChooseSheet(chosen: chosen));

  @override
  State<ChooseSheet> createState() => _ChooseSheetState();
}

class _ChooseSheetState extends State<ChooseSheet> {
  late List<Author> _chosen = [...widget.chosen];

  /// As many as the server takes for one thing. A few large groups go past that.
  static const _most = 500;

  void _add(List<Author> people) {
    final all = joined(_chosen, people);
    final over = all.length - _most;
    if (over > 0) voiceOf(context)(tr('You can choose {most} people.', {'most': _most}));
    // The new ones are in front of those who were there.
    setState(
      () =>
          _chosen = over > 0 ? [...all.take(all.length - _chosen.length - over), ..._chosen] : all,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    // However it's closed, who was chosen stays chosen.
    onPopInvokedWithResult: (popped, _) {
      if (!popped) Navigator.pop(context, _chosen);
    },
    child: TallSheet(
      title: tr('Chosen people'),
      button: FilledButton(
        onPressed: () => Navigator.pop(context, _chosen),
        child: Text(
          _chosen.isEmpty
              ? tr('Done')
              : tr('Done: {people}', {'people': peopleCount(_chosen.length)}),
        ),
      ),
      child: PeoplePicker(
        chosen: _chosen,
        onAdd: _add,
        onTakeOff: (person) => setState(
          () => _chosen = [
            for (final one in _chosen)
              if (one.handle != person.handle) one,
          ],
        ),
      ),
    ),
  );
}

/// [more] on top of [chosen], nobody twice.
List<Author> joined(List<Author> chosen, List<Author> more) {
  final there = {...handlesOf(chosen)};
  return [
    for (final one in more)
      if (there.add(one.handle ?? '')) one,
    ...chosen,
  ];
}

/// A group of people: a new one of those who were chosen, or changing one.
class CircleSheet extends ConsumerStatefulWidget {
  const CircleSheet._({this.circle, this.people = const []});

  final Circle? circle;
  final List<Author> people;

  /// Of these people.
  static Future<void> save(BuildContext context, List<Author> people) =>
      TallSheet.open<void>(context, (_) => CircleSheet._(people: people));

  static Future<void> change(BuildContext context, Circle circle) =>
      TallSheet.open<void>(context, (_) => CircleSheet._(circle: circle));

  @override
  ConsumerState<CircleSheet> createState() => _CircleSheetState();
}

class _CircleSheetState extends ConsumerState<CircleSheet> {
  late final _name = TextEditingController(text: widget.circle?.name);
  List<Author> _add = const [];
  Set<String> _off = const {};
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    setState(() => _busy = true);
    final actions = ref.read(peopleActionsProvider);
    final tell = voiceOf(context);
    final done = await runAction(
      context,
      () => switch (widget.circle) {
        null => actions.newCircle(name, _now(const [])),
        final circle => actions.changeCircle(
          circle,
          name: name == circle.name ? null : name,
          add: _add,
          takeOff: [for (final one in _off) Author(handle: one, name: one, avatar: null)],
        ),
      },
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!done) return;
    Navigator.pop(context);
    tell(tr('“{name}” is saved', {'name': name}));
  }

  Future<void> _forget(Circle circle) async {
    final sure = await surely(
      context,
      title: tr('Delete “{name}”?', {'name': circle.name}),
      action: tr('Delete group'),
      points: [
        (Icons.key_rounded, tr('Who may see something of yours already still can.')),
        forGood,
      ],
      grave: true,
    );
    if (!sure || !mounted) return;
    final gone = await runAction(
      context,
      () => ref.read(peopleActionsProvider).forgetCircle(circle),
    );
    if (gone && mounted) Navigator.pop(context);
  }

  List<Author> _now(List<Person> there) => joined(
    widget.circle == null
        ? [
            for (final one in widget.people)
              if (!_off.contains(one.handle)) one,
          ]
        : [
            for (final one in there)
              if (!_off.contains(one.handle)) one.author,
          ],
    _add,
  );

  @override
  Widget build(BuildContext context) {
    final circle = widget.circle;
    final all = circle == null ? null : ref.watch(circleProvider(circle.id));
    final people = _now(all?.value?.people ?? const []);
    return TallSheet(
      title: circle == null ? tr('New group') : tr('Change group'),
      action: circle == null
          ? null
          : IconButton(
              tooltip: tr('Delete group'),
              onPressed: _busy ? null : () => unawaited(_forget(circle)),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
      button: FilledButton(
        onPressed: _busy || _name.text.trim().isEmpty ? null : () => unawaited(_save()),
        child: Text(tr('Save')),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: TextField(
              key: const Key('group-name'),
              controller: _name,
              autofocus: circle == null,
              inputFormatters: atMost(60),
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Name of the group'),
                hintText: tr('Saturday journal club'),
              ),
            ),
          ),
          Expanded(
            child: all != null && !all.hasValue
                ? AsyncSection(
                    value: all,
                    onRetry: () => ref.invalidate(circleProvider(circle!.id)),
                    builder: (_) => const SizedBox.shrink(),
                  )
                : PeoplePicker(
                    groups: false,
                    chosen: people,
                    onAdd: (more) => setState(() {
                      final names = {...handlesOf(more)};
                      final back = _off.intersection(names);
                      _off = _off.difference(names);
                      _add = joined(_add, [
                        for (final one in more)
                          if (!back.contains(one.handle)) one,
                      ]);
                    }),
                    onTakeOff: (person) => setState(() {
                      final handle = person.handle;
                      if (handle == null) return;
                      final added = _add.any((one) => one.handle == handle);
                      _add = [
                        for (final one in _add)
                          if (one.handle != handle) one,
                      ];
                      if (!added) _off = {..._off, handle};
                    }),
                  ),
          ),
        ],
      ),
    );
  }
}
