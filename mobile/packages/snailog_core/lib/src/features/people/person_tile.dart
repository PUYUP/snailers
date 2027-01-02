import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../i18n/tr.dart';
import '../../ui/responsive.dart';
import '../feed/presentation/feed_card.dart' show AuthorAvatar;

/// A row in a list with a button that says something. Where letters are so large that it would
/// leave the name no room, it stands under it.
class ButtonTile extends StatelessWidget {
  const ButtonTile({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.button,
    this.onTap,
    super.key,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final Widget button;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final under = largeLetters(context);
    final about = Text(subtitle, maxLines: under ? 2 : 1, overflow: TextOverflow.ellipsis);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: leading,
      title: Text(
        title,
        maxLines: under ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      titleAlignment: under ? ListTileTitleAlignment.top : null,
      subtitle: under
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [about, button],
            )
          : about,
      trailing: under ? null : button,
      onTap: onTap,
    );
  }
}

/// Somebody in a list: their face, name and @handle, and what can be done with them.
class PersonTile extends StatelessWidget {
  const PersonTile(this.person, {this.onTap, this.trailing, this.button, this.note, super.key});

  final Author person;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// In place of [trailing], when it says something: [ButtonTile].
  final Widget? button;

  /// After the @handle.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final face = AuthorAvatar(name: person.name, url: person.avatar, size: 44);
    final name = person.name.isEmpty ? '@${person.handle}' : person.name;
    final about = [if (person.handle case final handle?) '@$handle', ?note].join('  ·  ');
    if (button case final button?) {
      return ButtonTile(leading: face, title: name, subtitle: about, button: button, onTap: onTap);
    }
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: face,
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Text(about, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

/// Everyone by their faces, one partly over the other: as many as there's room for, and how many
/// more there are.
class Faces extends StatelessWidget {
  const Faces(this.people, {required this.count, this.size = 34, this.most = 4, super.key});

  final List<Author> people;
  final int count;
  final double size;
  final int most;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final shown = people.take(count > most ? most - 1 : most).toList();
    final more = count - shown.length, step = size * 0.68;
    final places = shown.length + (more > 0 ? 1 : 0);
    if (places == 0) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: SizedBox(
        width: size + step * (places - 1),
        height: size,
        child: Stack(
          children: [
            for (final (index, one) in shown.indexed)
              PositionedDirectional(
                start: step * index,
                child: AuthorAvatar(name: one.name, url: one.avatar, size: size),
              ),
            if (more > 0)
              PositionedDirectional(
                start: step * shown.length,
                child: Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: colors.tertiary),
                  child: Text(
                    more > 99 ? '99+' : '+$more',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: size * (more > 99 ? 0.3 : 0.36),
                      fontWeight: FontWeight.w800,
                      color: colors.onTertiary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String peopleCount(int count) =>
    count == 1 ? tr('1 person') : tr('{count} people', {'count': count});
