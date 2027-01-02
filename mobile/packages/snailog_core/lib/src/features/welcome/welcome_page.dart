import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/language.dart';
import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../auth/presentation/auth_ui.dart' show AuthLink;
import '../home/home_order.dart' show hasDigitalProvider;
import '../modules/hobbies.dart';
import 'digital_scene.dart';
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
  int get _last => _digital ? 4 : 3;

  late final bool _digital = ref.read(hasDigitalProvider);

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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PageView(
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
                      if (_digital)
                        _StoryPage(
                          scene: const DigitalScene(),
                          title: tr('Then one with just a finger.'),
                          words: tr(
                            'Washi, stickers, photos and ink: a digital journal, for anywhere.',
                          ),
                        ),
                      _StoryPage(
                        scene: const YearScene(),
                        title: tr('Then a whole year of them.'),
                        words: tr('Every page kept, and you know how many stickers are left.'),
                        promise: tr('Everything starts private. You choose what others see.'),
                      ),
                      const _LanguagePage(),
                    ],
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: _Trail.height,
                    child: IgnorePointer(
                      child: _Trail(pages: _pages, page: _page, stops: _last),
                    ),
                  ),
                ],
              ),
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

  static const height = 62.0;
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

/// A scene over the words that go with it. The scene makes room for the words; where even
/// that isn't enough it scrolls, and an arrow says so.
class _Sheet extends StatefulWidget {
  const _Sheet({required this.scene, required this.children});

  final Widget scene;
  final List<Widget> children;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  final _scroll = ScrollController();
  bool _more = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _look(ScrollMetrics metrics) {
    final more = metrics.extentAfter > 8;
    if (more != _more) {
      // Told while it's being laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _more = more);
      });
    }
    return false;
  }

  void _down() {
    final end = _scroll.position.maxScrollExtent;
    if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(end);
    unawaited(
      _scroll.animateTo(
        end,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) => _look(notification.metrics),
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (notification) => _look(notification.metrics),
            // What goes on below fades away instead of ending at a line.
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (box) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black, _more ? Colors.transparent : Colors.black],
                stops: [math.max(0, 1 - 72 / box.height), 1],
              ).createShader(box),
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: IntrinsicHeight(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 12),
                          Flexible(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 96, maxHeight: 400),
                              child: _NoHeight(child: widget.scene),
                            ),
                          ),
                          const SizedBox(height: 18),
                          ...widget.children,
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_more)
          Align(
            alignment: Alignment.bottomCenter,
            child: ExcludeSemantics(
              child: IconButton.filled(
                onPressed: _down,
                style: IconButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                ),
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
              ),
            ),
          ),
      ],
    );
  }
}

/// [child] as high as there's room for, asking for none itself.
class _NoHeight extends SingleChildRenderObjectWidget {
  const _NoHeight({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderNoHeight();
}

class _RenderNoHeight extends RenderProxyBox {
  @override
  double computeMinIntrinsicHeight(double width) => 0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0;

  @override
  void performLayout() {
    child!.layout(BoxConstraints.tight(constraints.biggest));
    size = constraints.biggest;
  }
}

Widget _title(BuildContext context, String text) => Semantics(
  header: true,
  child: Text(
    text,
    textAlign: TextAlign.center,
    style: AppTheme.handwritten(
      fontSize: 36,
      height: 1.05,
      color: Theme.of(context).colorScheme.onSurface,
    ),
  ),
);

class _StoryPage extends StatelessWidget {
  const _StoryPage({required this.scene, required this.title, required this.words, this.promise});

  final Widget scene;
  final String title;
  final String words;

  /// What they can count on, with a lock: no part of the story.
  final String? promise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Sheet(
      scene: scene,
      children: [
        _title(context, title),
        const SizedBox(height: 12),
        Text(
          words,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (promise case final promise?) ...[const SizedBox(height: 18), _Promise(promise)],
        // The snail walks here.
        const SizedBox(height: _Trail.height),
      ],
    );
  }
}

class _Promise extends StatelessWidget {
  const _Promise(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Icon(Icons.lock_outline_rounded, size: 24, color: colors.onSecondaryContainer),
              Flexible(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: colors.onSecondaryContainer, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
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
      children: [
        _title(context, tr('Choose your language')),
        const SizedBox(height: 16),
        const LanguageChoice(),
      ],
    );
  }
}
