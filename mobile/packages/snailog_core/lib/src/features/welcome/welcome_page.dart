import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/language.dart';
import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../auth/presentation/auth_ui.dart' show AuthLink;
import '../modules/hobbies.dart';
import 'scenes.dart';
import 'welcomed.dart';

/// The first thing someone new sees: the snail crosses the page, tells a short story, asks
/// which language to speak, and leads to an account. Once on each device.
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  final _pages = PageController();
  bool _opened = false;
  int _page = 0;

  /// The page with the languages, after the story.
  static const _last = 3;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _opened = true;
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _open() {
    if (mounted && !_opened) setState(() => _opened = true);
  }

  void _goTo(int page) {
    if (MediaQuery.disableAnimationsOf(context)) return _pages.jumpToPage(page);
    unawaited(
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInOutCubic,
      ),
    );
  }

  void _leaveFor(String route) {
    ref.read(welcomedProvider.notifier).done();
    // On top, so that going back leads to the languages again.
    unawaited(context.push(route));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _page == 0,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _goTo(_page - 1);
    },
    child: Scaffold(
      body: CustomPaint(
        painter: PaperPrintPainter(PaperPrint.dots, ink: Theme.of(context).colorScheme.onSurface),
        child: SafeArea(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: _opened
                ? _story(context)
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _open,
                    child: SizedBox.expand(
                      child: OpeningScene(appName: ref.watch(hobbyProvider).appName, onDone: _open),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );

  Widget _story(BuildContext context) {
    final last = _page == _last;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (page) => setState(() => _page = page),
                children: [
                  _StoryPage(
                    scene: const DrawerScene(),
                    title: tr('Once there was a drawer full of stickers.'),
                    words: tr('Every one of them too pretty to use.'),
                  ),
                  _StoryPage(
                    scene: const PageScene(),
                    title: tr('One evening, a page.'),
                    words: tr(
                      'Made live, as slowly as a snail. Someone watched and sent stickers.',
                    ),
                  ),
                  _StoryPage(
                    scene: const YearScene(),
                    title: tr('Then a whole year of them.'),
                    words: tr('Every page kept, and you know how many stickers are left.'),
                  ),
                  const _LanguagePage(),
                ],
              ),
            ),
            SizedBox(
              height: 62,
              child: _Trail(pages: _pages, page: _page, stops: _last),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: FilledButton(
                onPressed: () => last ? _leaveFor(Routes.signUp) : _goTo(_page + 1),
                child: Text(last ? tr('Create an account') : tr('Next')),
              ),
            ),
            const SizedBox(height: 4),
            if (last)
              AuthLink(
                prompt: tr('Already have an account?'),
                action: tr('Sign in'),
                onPressed: () => _leaveFor(Routes.signIn),
              )
            else
              TextButton(onPressed: () => _goTo(_last), child: Text(tr('Skip the story'))),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}

/// The snail walks on as the pages turn, tape behind it, and is off on the last one.
class _Trail extends StatelessWidget {
  const _Trail({required this.pages, required this.page, required this.stops});

  final PageController pages;

  /// Where they lie open; [pages] can't tell while it's being laid out anew.
  final int page;
  final int stops;

  static const _snail = 54.0;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: pages,
        builder: (context, _) {
          final page = pages.hasClients && pages.position.haveDimensions
              ? pages.page!
              : this.page.toDouble();
          // A stop for each page of the story; from the last one out of sight.
          final room = box.maxWidth - 56 - _snail;
          final x = page <= stops - 1
              ? 28 + room * (0.08 + 0.84 * page / (stops - 1))
              : 28 + room * 0.92 + (box.maxWidth - room * 0.92) * (page - (stops - 1));
          final bob = math.sin(page * math.pi * 6).abs() * 3;
          final gone = (page - (stops - 1)).clamp(0.0, 1.0);
          return ClipRect(
            child: Stack(
              children: [
                Positioned(
                  left: -8,
                  bottom: 0,
                  child: Opacity(
                    opacity: 1 - gone,
                    child: WashiTape(
                      color: const Color(0xFFF5B63F),
                      pattern: WashiPattern.stripes,
                      width: x + 8 + _snail * 0.3,
                      height: 14,
                    ),
                  ),
                ),
                Positioned(
                  left: x,
                  bottom: 12 + bob,
                  child: const Snail(width: _snail),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// A scene over the words that go with it. Scrolls where the words need more room.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.scene, required this.below, required this.children});

  final Widget scene;

  /// The room to leave for [children].
  final double below;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final height = (box.maxHeight - below).clamp(120.0, 400.0);
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 20),
              SizedBox(height: height, child: scene),
              const SizedBox(height: 24),
              ...children,
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

Widget _title(BuildContext context, String text) => Semantics(
  header: true,
  child: Text(
    text,
    textAlign: TextAlign.center,
    style: AppTheme.handwriting.copyWith(
      fontSize: 36,
      height: 1.05,
      color: Theme.of(context).colorScheme.onSurface,
    ),
  ),
);

class _StoryPage extends StatelessWidget {
  const _StoryPage({required this.scene, required this.title, required this.words});

  final Widget scene;
  final String title;
  final String words;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Sheet(
      scene: scene,
      below: 190,
      children: [
        _title(context, title),
        const SizedBox(height: 12),
        Text(
          words,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _LanguagePage extends ConsumerWidget {
  const _LanguagePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(languageProvider);
    return _Sheet(
      scene: HelloScene(hello: chosen.hello),
      below: 270,
      children: [
        _title(context, tr('Choose your language')),
        const SizedBox(height: 20),
        for (final language in AppLanguage.values) ...[
          _LanguageCard(
            language: language,
            chosen: language == chosen,
            onTap: () => ref.read(languageProvider.notifier).choose(language),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// A language, called what it calls itself.
class _LanguageCard extends StatelessWidget {
  const _LanguageCard({required this.language, required this.chosen, required this.onTap});

  final AppLanguage language;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: Material(
        color: chosen ? colors.primaryContainer : colors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: chosen ? colors.primary : colors.outline, width: chosen ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    language.ownName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: chosen ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  chosen ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: chosen ? colors.primary : colors.outline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
