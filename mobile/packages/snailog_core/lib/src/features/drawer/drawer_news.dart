import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/washi.dart';
import '../feed/presentation/feed_card.dart' show AuthorAvatar;
import 'drawer_view.dart';
import '../../i18n/tr.dart';

/// In the feed: what's new in someone's drawer, all of a day on one card.
class DrawerNews extends StatelessWidget {
  const DrawerNews({required this.activity, super.key});

  final Activity activity;

  static const _photos = 3;

  /// "added Teal pen", "has 3 new tools". Only the first few of the [count] come along.
  static String words(List<DrawerItem> items, int count) {
    if (count <= 1) return tr('added {name}', {'name': items.first.name});
    final what = items.every((item) => item.kind == KindEnum.durable)
        ? tr('tools')
        : items.every((item) => item.kind == KindEnum.consumable)
        ? tr('materials')
        : tr('things to show');
    return tr('has {length} new {what}', {'length': count, 'what': what});
  }

  @override
  Widget build(BuildContext context) {
    final items = activity.shown;
    final count = math.max(items.length, activity.shownCount);
    final news = words(items, count);
    final text = Theme.of(context).textTheme;
    final maker = activity.actor;
    final handle = maker.handle;
    void open() => context.push(
      count == 1 || handle == null
          ? Routes.drawerItem(items.first.id)
          : Routes.author(handle, drawer: true),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: TapedPaper(
        color: AppTheme.butter,
        tape: const Color(0xFFF5B63F),
        pattern: WashiPattern.zigzag,
        tapeAt: const Alignment(0.7, 0),
        tilt: -0.4,
        label: '${maker.name} $news',
        holdsButton: true,
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AuthorAvatar(name: maker.name, url: maker.avatar),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: maker.name,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(text: ' $news'),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyLarge?.copyWith(color: AppTheme.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                spacing: 10,
                children: [
                  for (final (index, item) in items.take(_photos).indexed)
                    Expanded(
                      child: AspectRatio(
                        aspectRatio: items.length == 1 ? 16 / 10 : 0.9,
                        child: Transform.rotate(
                          angle: const [-0.045, 0.025, 0.05][index],
                          child: Semantics(
                            button: true,
                            label: item.name,
                            child: GestureDetector(
                              onTap: () => context.push(Routes.drawerItem(item.id)),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: AppTheme.print,
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: paperShadow,
                                ),
                                child: SizedBox.expand(child: DrawerPhoto(item, radius: 9)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
