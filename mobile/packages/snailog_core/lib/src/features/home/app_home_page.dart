import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../routing/router.dart';
import '../modules/hobbies.dart';
import '../notifications/application/notifications_providers.dart';

/// One box on the home grid: a part of the app.
@immutable
class _Section {
  const _Section(this.label, this.icon, this.tile, this.ink, this.route, {this.badge = 0});

  final String label;
  final IconData icon;
  final Color tile;
  final Color ink;
  final String route;

  /// Unread things behind it, shown on the box.
  final int badge;
}

/// Home: the app's parts as a grid of boxes, under a plain top bar. No tab bar; each
/// part opens full screen and its Home button comes back here.
class AppHomePage extends ConsumerWidget {
  const AppHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final hobby = ref.watch(hobbyProvider);
    final unread = ref.watch(unreadCountProvider).value?.count ?? 0;
    final sections = [
      _Section(
        'Feed',
        Icons.dynamic_feed_outlined,
        const Color(0xFFDCE6F3),
        const Color(0xFF2B5797),
        Routes.feed,
      ),
      _Section(
        hobby.inventoryLabel,
        Icons.inventory_2_outlined,
        hobby.tile,
        hobby.ink,
        Routes.inventory,
      ),
      _Section(
        'Live',
        Icons.radio_button_checked,
        const Color(0xFFF8DDDA),
        const Color(0xFFB3261E),
        Routes.live,
      ),
      _Section(
        'My creations',
        Icons.photo_library_outlined,
        const Color(0xFFE3DCF2),
        const Color(0xFF4F378A),
        Routes.me,
      ),
      _Section(
        'Notifications',
        Icons.notifications_none_rounded,
        const Color(0xFFF5E6B8),
        const Color(0xFF6E5110),
        Routes.notifications(),
        badge: unread,
      ),
      _Section(
        'Account',
        Icons.person_outline,
        const Color(0xFFD8E8D2),
        const Color(0xFF2F5D3A),
        Routes.profile,
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          header: true,
          child: Text(
            hobby.appName,
            style: theme.appBarTheme.titleTextStyle?.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(unreadCountProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 24, 12, 32),
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                // About 130 px a box: 3 a row on a phone, up to 6 on a tablet, centred.
                final room = math.min(constraints.maxWidth, 840.0);
                final columns = (room / 130).floor().clamp(3, 6);
                return Wrap(
                  alignment: WrapAlignment.center,
                  runSpacing: 22,
                  children: [
                    for (final section in sections)
                      SizedBox(
                        width: room / columns,
                        child: _SectionBox(section: section),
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
  const _SectionBox({required this.section});

  final _Section section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = section.badge;
    return Semantics(
      button: true,
      label: [section.label, if (badge > 0) '$badge unread'].join(', '),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push(section.route),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: section.tile,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(section.icon, size: 38, color: section.ink),
                  ),
                  if (badge > 0)
                    Positioned(
                      top: -6,
                      right: -8,
                      child: Badge(
                        label: Text(badge > 99 ? '99+' : '$badge'),
                        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        largeSize: 22,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                section.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
