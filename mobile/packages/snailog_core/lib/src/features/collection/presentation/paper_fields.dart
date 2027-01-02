import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/limits.dart';
import '../../../ui/responsive.dart';
import '../../../ui/washi.dart';
import 'labels.dart';
import '../../../i18n/tr.dart';

/// "#Washi, cat" -> ["washi", "cat"]
List<String> parseTags(String text) => {
  for (final word in text.split(RegExp(r'[\s,]+')))
    if (word.replaceAll('#', '').trim().toLowerCase() case final tag when tag.isNotEmpty) tag,
}.toList();

/// The small word above something to fill in on paper.
class PaperLabel extends StatelessWidget {
  const PaperLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// Written straight on the paper: a line under it (or nothing), no box around it.
InputDecoration paperInput(
  BuildContext context,
  String? hint, {
  bool line = true,
  bool bold = false,
  String? error,
}) {
  final colors = Theme.of(context).colorScheme;
  InputBorder edge(Color color, double width) => line
      ? UnderlineInputBorder(
          borderSide: BorderSide(color: color, width: width),
        )
      : InputBorder.none;
  final rest = bold ? edge(colors.onSurface, 2) : edge(colors.outline, 1.4);
  return InputDecoration(
    hintText: hint,
    // An example must not pass for something already filled in.
    hintStyle: TextStyle(
      fontWeight: FontWeight.w400,
      color: colors.onSurfaceVariant.withValues(alpha: 0.72),
    ),
    errorText: error,
    filled: false,
    isDense: true,
    contentPadding: line ? const EdgeInsets.only(top: 6, bottom: 9) : EdgeInsets.zero,
    border: rest,
    enabledBorder: rest,
    focusedBorder: line ? edge(colors.primary, 2) : InputBorder.none,
    errorBorder: edge(colors.error, 2),
    focusedErrorBorder: edge(colors.error, 2),
  );
}

/// One labelled line to fill in.
class PaperField extends StatelessWidget {
  const PaperField({
    required this.label,
    required this.controller,
    this.fieldKey,
    this.hint,
    this.validator,
    this.keyboardType,
    this.capitalization = TextCapitalization.none,
    this.maxLines = 1,
    this.maxLength,
    this.style,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final Key? fieldKey;
  final String? hint;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final TextCapitalization capitalization;
  final int? maxLines;
  final int? maxLength;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      PaperLabel(label),
      Semantics(
        label: label,
        child: TextFormField(
          key: fieldKey,
          controller: controller,
          validator: validator,
          keyboardType: keyboardType,
          autocorrect: capitalization == TextCapitalization.sentences,
          textCapitalization: capitalization,
          maxLines: maxLines,
          maxLength: maxLength,
          buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
          style: style ?? Theme.of(context).textTheme.titleMedium,
          decoration: paperInput(context, hint),
        ),
      ),
    ],
  );
}

/// The name, big like a title.
class NameField extends StatelessWidget {
  const NameField({required this.controller, this.hint = 'Give it a name', this.error, super.key});

  final TextEditingController controller;
  final String hint;
  final String? error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PaperLabel(tr('Name')),
      Semantics(
        label: tr('Name'),
        child: TextField(
          key: const Key('name'),
          controller: controller,
          inputFormatters: atMost(Limits.name),
          textCapitalization: TextCapitalization.sentences,
          minLines: 1,
          maxLines: 3,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontSize: 25, fontWeight: FontWeight.w800),
          decoration: paperInput(context, tr(hint), bold: true, error: error),
        ),
      ),
    ],
  );
}

/// Notes on ruled lines, as many as it takes.
class NotesField extends StatelessWidget {
  const NotesField({required this.controller, required this.hint, super.key});

  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = theme.textTheme.bodyMedium!.copyWith(fontSize: 16, height: 30 / 16);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaperLabel(tr('Notes')),
        CustomPaint(
          painter: _RuledLines(
            color: colors.outline,
            step: MediaQuery.textScalerOf(context).scale(16) * 30 / 16,
          ),
          child: Semantics(
            label: tr('Notes'),
            child: TextField(
              key: const Key('notes'),
              controller: controller,
              inputFormatters: atMost(Limits.text),
              textCapitalization: TextCapitalization.sentences,
              minLines: 3,
              maxLines: null,
              style: style,
              strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
              decoration: paperInput(context, hint, line: false).copyWith(
                hintStyle: style.copyWith(color: colors.onSurfaceVariant),
                hintMaxLines: 3,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Who sees it, and what that means: nobody else, whoever has the link, everyone. What somebody
/// made can also be for chosen people or their followers ([people]).
/// Whatever somebody makes or adds starts private, and it says so here.
class VisibilityPicker extends StatelessWidget {
  const VisibilityPicker({
    required this.value,
    required this.onChanged,
    this.people,
    this.explain,
    this.action,
    super.key,
  });

  final VisibilityEnum value;

  /// Who the chosen people are (`ChosenPeople`), for what can be for them. Without it there are
  /// three choices.
  final Widget? people;
  final ValueChanged<VisibilityEnum> onChanged;

  /// What each means, where that's something else than for a thing in the drawer.
  final String Function(VisibilityEnum visibility)? explain;

  /// With the explanation: "Copy link".
  final Widget? action;

  static const _three = [
    [VisibilityEnum.private, VisibilityEnum.unlisted, VisibilityEnum.public],
  ];

  /// From the fewest to everyone.
  static const _five = [
    [VisibilityEnum.private, VisibilityEnum.selected, VisibilityEnum.followers],
    [VisibilityEnum.unlisted, VisibilityEnum.public],
  ];

  /// The same with letters for which a third of the page is too little.
  static const _fiveLarge = [
    [VisibilityEnum.private, VisibilityEnum.selected],
    [VisibilityEnum.followers, VisibilityEnum.unlisted],
    [VisibilityEnum.public],
  ];

  static IconData iconOf(VisibilityEnum visibility) => switch (visibility) {
    VisibilityEnum.private => Icons.lock_outline_rounded,
    VisibilityEnum.selected => Icons.key_rounded,
    VisibilityEnum.followers => Icons.group_outlined,
    VisibilityEnum.unlisted => Icons.link_rounded,
    _ => Icons.public_rounded,
  };

  static double _twoLines(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!;
    return MediaQuery.textScalerOf(context).scale(style.fontSize!) * (style.height ?? 1.3) * 2;
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (at, row)
          in (people == null
                  ? _three
                  : largeLetters(context)
                  ? _fiveLarge
                  : _five)
              .indexed) ...[
        if (at > 0) const SizedBox(height: 8),
        Row(
          spacing: 8,
          children: [
            for (final option in row)
              Expanded(
                child: ChoiceTile(
                  label: option.label,
                  icon: iconOf(option),
                  chosen: option == value,
                  onTap: () => onChanged(option),
                ),
              ),
          ],
        ),
      ],
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: ConstrainedBox(
              // Two lines, also where one will do: nothing moves under the finger.
              constraints: BoxConstraints(minHeight: _twoLines(context)),
              child: Text(
                [
                  explain?.call(value) ?? value.explanation,
                  if (value == VisibilityEnum.private) tr('Everything in snailog starts private.'),
                ].join('\n'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          if (action case final action? when !largeLetters(context)) ...[
            const SizedBox(width: 10),
            action,
          ],
        ],
      ),
      // Under it with large letters: beside it there'd be a word to a line.
      if (action case final action? when largeLetters(context))
        Align(alignment: AlignmentDirectional.centerStart, child: action),
      if (people case final people? when value == VisibilityEnum.selected) ...[
        const SizedBox(height: 12),
        people,
      ],
    ],
  );
}

/// − 3 +, the number typed or stepped.
class CountField extends StatelessWidget {
  const CountField({
    required this.controller,
    required this.onChanged,
    this.fieldKey,
    this.big = false,
    super.key,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final Key? fieldKey;
  final bool big;

  void _step(int by) {
    final next = ((int.tryParse(controller.text) ?? 0) + by).clamp(1, 9999);
    controller.text = '$next';
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final size = big ? 52.0 : 40.0;
    Widget button(IconData icon, String tooltip, int by, Color fill, Color ink) => IconButton(
      tooltip: tooltip,
      onPressed: () => _step(by),
      style: IconButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: ink,
        minimumSize: Size.square(size),
        fixedSize: Size.square(size),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: big ? 26 : 20),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove_rounded, tr('Less'), -1, colors.surface, colors.onSurface),
        SizedBox(
          width: big ? 104 : 44,
          child: TextFormField(
            key: fieldKey,
            controller: controller,
            onChanged: (_) => onChanged(),
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? tr('At least 1') : null,
            style: big
                ? theme.textTheme.displaySmall?.copyWith(fontSize: 40, fontWeight: FontWeight.w800)
                : theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            decoration: paperInput(context, null, line: false),
          ),
        ),
        button(Icons.add_rounded, tr('More'), 1, colors.tertiary, colors.onTertiary),
      ],
    );
  }
}

/// The lines of a notebook, one under each line of text.
class _RuledLines extends CustomPainter {
  const _RuledLines({required this.color, required this.step});

  final Color color;
  final double step;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    for (var y = step - 1; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_RuledLines old) => old.color != color || old.step != step;
}

/// Hashtags as stickers, each peeled off with its ✕; "+ Hashtag" turns into a field.
class TagStickers extends StatefulWidget {
  const TagStickers({required this.tags, required this.onChanged, super.key});

  final List<String> tags;
  final ValueChanged<List<String>> onChanged;

  @override
  State<TagStickers> createState() => _TagStickersState();
}

class _TagStickersState extends State<TagStickers> {
  static const _colors = [AppTheme.sage, AppTheme.lilac, AppTheme.butter, AppTheme.rose];

  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _typing) _add(done: true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add({bool done = false}) {
    final added = parseTags(_text.text);
    _text.clear();
    if (added.isNotEmpty) {
      widget.onChanged(
        {
          ...widget.tags,
          for (final tag in added) tag.characters.take(Limits.hashtag).toString(),
        }.take(Limits.hashtags).toList(),
      );
    }
    if (done || added.isEmpty) {
      setState(() => _typing = false);
    } else {
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700);
    return Wrap(
      spacing: 8,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (index, tag) in widget.tags.indexed)
          Transform.rotate(
            angle: (index.isEven ? -1.5 : 1) * 3.1416 / 180,
            child: Material(
              color: _colors[index % _colors.length].of(context),
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 14),
                  Flexible(
                    child: Text(
                      '#$tag',
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(color: AppTheme.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Remove #{tag}', {'tag': tag}),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(38, 38),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: AppTheme.ink,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    onPressed: () => widget.onChanged([
                      for (final other in widget.tags)
                        if (other != tag) other,
                    ]),
                  ),
                ],
              ),
            ),
          ),
        if (_typing)
          SizedBox(
            width: 150,
            child: TextField(
              key: const Key('new-tag'),
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              autocorrect: false,
              style: style,
              textInputAction: TextInputAction.done,
              // Keeps the field open for the next one.
              onEditingComplete: _add,
              decoration: const InputDecoration(
                hintText: '#washi',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          )
        else if (widget.tags.length < Limits.hashtags)
          DashedButton(
            radius: 20,
            onTap: () => setState(() => _typing = true),
            child: Padding(
              padding: EdgeInsets.fromLTRB(10, 8, 14, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: 18),
                  SizedBox(width: 4),
                  Text(tr('Hashtag')),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// One of a few big answers side by side; the chosen one is sunny and a little askew.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    required this.label,
    required this.icon,
    required this.chosen,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = chosen ? colors.onTertiary : colors.onSurface;
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      child: AnimatedRotation(
        turns: chosen ? -1.5 / 360 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: Material(
          color: chosen ? colors.tertiary : colors.surface,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
              child: Column(
                children: [
                  Icon(icon, size: 26, color: ink),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
