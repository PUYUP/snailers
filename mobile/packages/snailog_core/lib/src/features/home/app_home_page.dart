import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/snail.dart';
import '../modules/hobbies.dart';
import '../notifications/application/notifications_providers.dart';

/// One box on the home grid: a part of the app.
@immutable
class _Section {
  const _Section(this.label, this.icon, this.tile, this.route, {this.badge = 0});

  final String label;
  final IconData icon;
  final Color tile;
  final String route;

  /// Unread things behind it, shown on the box.
  final int badge;
}

/// Home: the app's parts as a grid of big pastel cards under the app's name. No tab bar; each
/// part opens full screen and its Home button comes back here.
class AppHomePage extends ConsumerWidget {
  const AppHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final hobby = ref.watch(hobbyProvider);
    final unread = ref.watch(unreadCountProvider).value?.count ?? 0;
    final sections = [
      _Section('Feed', Icons.dynamic_feed_outlined, AppTheme.butter, Routes.feed),
      _Section(hobby.materialsLabel, Icons.inventory_2_outlined, AppTheme.sage, Routes.materials),
      _Section(hobby.toolsLabel, Icons.handyman_outlined, AppTheme.lilac, Routes.tools),
      _Section('Live', Icons.radio_button_checked, AppTheme.rose, Routes.live),
      _Section('My creations', Icons.photo_library_outlined, AppTheme.peach, Routes.me),
      _Section(
        'Notifications',
        Icons.notifications_none_rounded,
        AppTheme.sand,
        Routes.notifications(),
        badge: unread,
      ),
      _Section('Account', Icons.person_outline, AppTheme.butter, Routes.profile),
    ];
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 88,
        titleSpacing: 24,
        title: Row(
          children: [
            const Snail(width: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  hobby.appName,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineMedium,
                ),
              ),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(unreadCountProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                // The feed across the top; the other six two a row on a phone, three on a
                // small tablet, all in one on a wide one.
                const gap = 16.0;
                final room = math.min(constraints.maxWidth, 1080.0);
                final columns = room >= 840 ? 6 : (room >= 552 ? 3 : 2);
                return Wrap(
                  alignment: WrapAlignment.center,
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final (index, section) in sections.indexed)
                      SizedBox(
                        width: index == 0
                            ? room
                            : ((room - gap * (columns - 1)) / columns).floorToDouble(),
                        child: _SectionBox(section: section, wide: index == 0),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionBox extends StatelessWidget {
  const _SectionBox({required this.section, this.wide = false});

  final _Section section;

  /// Across the whole grid: lower, its name beside the icon.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = section.badge;
    final icon = Container(
      width: 56,
      height: 56,
      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      child: Icon(section.icon, size: 28, color: AppTheme.ink),
    );
    final label = Text(
      section.label,
      maxLines: 2,
      style: theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: AppTheme.ink,
      ),
    );
    return Semantics(
      button: true,
      label: [section.label, if (badge > 0) '$badge unread'].join(', '),
      excludeSemantics: true,
      child: Material(
        color: section.tile,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(section.route),
          child: Container(
            constraints: BoxConstraints(minHeight: wide ? 96 : 152),
            padding: const EdgeInsets.all(18),
            child: wide
                ? Row(
                    children: [
                      icon,
                      const SizedBox(width: 16),
                      Expanded(child: label),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          icon,
                          const Spacer(),
                          if (badge > 0)
                            Badge(
                              label: Text(badge > 99 ? '99+' : '$badge'),
                              textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              largeSize: 24,
                            ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      label,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
