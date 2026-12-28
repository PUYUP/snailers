import 'package:material_ui/material_ui.dart';

import '../collection/presentation/paper_fields.dart' show TagStickers;

/// Where something that's being made gets its hashtags, as on the form of a creation; those
/// used before are one tap away.
class TagSpot extends StatelessWidget {
  const TagSpot({required this.tags, required this.known, required this.onChanged, super.key});

  final List<String> tags;

  /// Used before, the most used first.
  final List<String> known;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final others = [...known.where((tag) => !tags.contains(tag)).take(12)];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          // With many of them it scrolls, so what's made stays in view.
          constraints: const BoxConstraints(maxHeight: 104),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
            child: TagStickers(tags: tags, onChanged: onChanged),
          ),
        ),
        if (others.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: others.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, index) => Center(
                child: ActionChip(
                  label: Text('#${others[index]}'),
                  onPressed: () => onChanged([...tags, others[index]]),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A hashtag still being typed joins the others as its field loses focus.
Future<void> tagsTyped(BuildContext context) {
  FocusScope.of(context).unfocus();
  return Future<void>.delayed(Duration.zero);
}
