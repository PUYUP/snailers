import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import 'pro_status.dart';

/// Where a plan is changed or stopped.
String storeName(String store) => switch (store) {
  'play_store' => 'Google Play',
  'app_store' || 'mac_app_store' => 'the App Store',
  _ => 'the store you bought it from',
};

/// The way to snailog PRO, on the account page. Not there while it isn't sold.
class ProEntry extends ConsumerWidget {
  const ProEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pro = ref.watch(proProvider);
    if (pro == null || !pro.onSale) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final words = pro.member
        ? 'Thank you for keeping the snail going'
        : 'More ways to show what you make';
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: TapedPaper(
        key: const Key('pro'),
        color: AppTheme.butter,
        tape: const Color(0xFFA08BE0),
        pattern: WashiPattern.dots,
        print: PaperPrint.dots,
        tapeAt: const Alignment(-0.8, 0),
        tilt: -0.6,
        label: 'snailog PRO. $words',
        onTap: () => context.push(Routes.pro),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 18, 20),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      'snailog PRO',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(words, style: theme.textTheme.bodyMedium?.copyWith(color: AppTheme.ink)),
                  ],
                ),
              ),
              const Snail(width: 64),
            ],
          ),
        ),
      ),
    );
  }
}
