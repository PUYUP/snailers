import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:snailog_api/api_v1.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/responsive.dart';
import '../../ui/washi.dart';
import '../collection/presentation/item_steps.dart' show itemBar;
import '../pro/pro_badge.dart';
import '../pro/pro_status.dart';
import 'book_choice.dart';
import 'book_maker.dart';
import 'book_pages.dart';
import '../../i18n/tr.dart';

/// Every page of the book as it will be printed, and the PDF of it.
class LookInsidePage extends ConsumerStatefulWidget {
  const LookInsidePage({
    required this.span,
    required this.creations,
    required this.choices,
    required this.maker,
    super.key,
  });

  final BookSpan span;
  final List<BookCreation> creations;
  final BookChoices choices;
  final String maker;

  @override
  ConsumerState<LookInsidePage> createState() => _LookInsidePageState();
}

class _LookInsidePageState extends ConsumerState<LookInsidePage> {
  static const _thumb = 52.0;
  static const _between = 9.0;

  final _pages = PageController();
  final _strip = ScrollController();
  final _button = GlobalKey();

  /// Empty while they're laid out.
  List<BookLeaf> _leaves = const [];
  bool _laying = false;
  int _at = 0;

  /// The page that's being made; null when none is.
  int? _making;

  /// Made, and not to be made again.
  XFile? _book;

  String get _fileName => 'snailog-${widget.span.days.replaceAll(' ', '-')}.pdf';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Not again when only the window's size changes.
    if (_leaves.isEmpty && !_laying) unawaited(_lay());
  }

  /// A month is there at once. A year of hundreds takes seconds: a little at a time, so the
  /// phone goes on meanwhile.
  Future<void> _lay() async {
    _laying = true;
    final busy = Stopwatch()..start();
    var leaves = const <BookLeaf>[];
    for (leaves in layBookInSteps(
      context,
      span: widget.span,
      creations: widget.creations,
      choices: widget.choices,
      maker: widget.maker,
    )) {
      if (busy.elapsedMilliseconds < 12) continue;
      await Future<void>.delayed(const Duration(milliseconds: 1));
      if (!mounted) return;
      busy.reset();
    }
    setState(() {
      _leaves = leaves;
      _laying = false;
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _strip.dispose();
    super.dispose();
  }

  void _go(int page) {
    if (page < 0 || page >= _leaves.length) return;
    // A long way isn't leafed through page by page.
    if (MediaQuery.disableAnimationsOf(context) || (page - _at).abs() > 3) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _turned(int page) {
    setState(() => _at = page);
    if (!_strip.hasClients) return;
    final position = _strip.position;
    final middle = page * (_thumb + _between) + _thumb / 2 + 20 - position.viewportDimension / 2;
    _strip.animateTo(
      middle.clamp(0, position.maxScrollExtent),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _download() {
    if (!ref.read(hasEverythingProvider)) {
      context.push(Routes.pro);
      return;
    }
    if (_book case final book?) {
      _hand(book);
    } else {
      setState(() => _making = 0);
    }
  }

  Future<void> _hand(XFile book) async {
    final box = _button.currentContext?.findRenderObject() as RenderBox?;
    try {
      await ref.read(shareBookProvider)(
        book,
        _fileName,
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object catch (error) {
      debugPrint('Sharing the book failed: $error');
      _say(tr('Couldn\'t open the PDF. Try again.'));
    }
  }

  void _say(String words) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(words)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final making = _making;
    final count = _leaves.length;
    return Scaffold(
      appBar: itemBar(context, title: widget.span.title),
      body: DottedPage(
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: making != null
                      ? _maker()
                      : count == 0
                      ? const Center(
                          child: SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 1.6),
                          ),
                        )
                      : _reader(context),
                ),
              ),
              if (making == null && count > 0) ...[
                SizedBox(height: 82, child: Center(child: _thumbs(theme.colorScheme))),
                const SizedBox(height: 12),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  count == 0
                      ? tr('Gathering your pages…')
                      : making == null
                      ? tr('{count} pages, A5, ready to print', {'count': count})
                      : tr('Making page {x} of {count}', {'x': making + 1, 'count': count}),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Padding(
                padding: readable(context, const EdgeInsets.fromLTRB(20, 16, 20, 16), max: 480),
                child: making == null
                    ? FilledButton(
                        key: _button,
                        onPressed: count == 0 ? null : _download,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 10,
                          children: [
                            Flexible(child: Text(tr('Download PDF'))),
                            if (!ref.watch(hasEverythingProvider)) const ProBadge(),
                          ],
                        ),
                      )
                    : Column(
                        spacing: 10,
                        children: [
                          LinearProgressIndicator(
                            value: making / count,
                            minHeight: 8,
                            borderRadius: BorderRadius.circular(4),
                            color: AppTheme.orange,
                            backgroundColor: theme.colorScheme.outlineVariant,
                          ),
                          TextButton(
                            onPressed: () => setState(() => _making = null),
                            child: Text(tr('Stop')),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _maker() => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 44),
      child: _Lying(
        child: BookMaker(
          pages: _leaves,
          title:
              '${widget.span.days}${widget.maker.isEmpty ? '' : tr(', by {maker}', {'maker': widget.maker})}',
          fileName: _fileName,
          onPage: (page) => setState(() => _making = page),
          onDone: (book) {
            setState(() {
              _making = null;
              _book = book;
            });
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _hand(book);
            });
          },
          onFailed: (error) {
            setState(() => _making = null);
            _say(
              error is PhotoMissing
                  ? tr(
                      'A photo couldn\'t be loaded, so the book isn\'t finished. Check your connection and try again.',
                    )
                  : tr('Couldn\'t make the book. Try again.'),
            );
          },
        ),
      ),
    ),
  );

  Widget _reader(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      PageView.builder(
        controller: _pages,
        itemCount: _leaves.length,
        onPageChanged: _turned,
        itemBuilder: (context, index) => Semantics(
          label: tr('Page {x} of {length}', {'x': index + 1, 'length': _leaves.length}),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 44),
              child: _Lying(child: BookPageView(_leaves[index])),
            ),
          ),
        ),
      ),
      for (final (tip, icon, side, to) in [
        (tr('Page before'), Icons.chevron_left_rounded, Alignment.centerLeft, _at - 1),
        (tr('Next page'), Icons.chevron_right_rounded, Alignment.centerRight, _at + 1),
      ])
        if (to >= 0 && to < _leaves.length)
          Align(
            alignment: side,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: IconButton(
                tooltip: tip,
                style: IconButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
                  fixedSize: const Size.square(44),
                  elevation: 3,
                  shadowColor: const Color(0x664A301C),
                ),
                onPressed: () => _go(to),
                icon: Icon(icon),
              ),
            ),
          ),
    ],
  );

  Widget _thumbs(ColorScheme colors) => BookThumbs(
    child: ListView.separated(
      controller: _strip,
      scrollDirection: Axis.horizontal,
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: _leaves.length,
      separatorBuilder: (_, _) => const SizedBox(width: _between),
      itemBuilder: (context, index) => Center(
        child: Semantics(
          button: true,
          selected: index == _at,
          label: tr('Page {x}', {'x': index + 1}),
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () => _go(index),
            child: Container(
              width: _thumb,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: index == _at ? colors.tertiary : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: FittedBox(child: RepaintBoundary(child: BookPageView(_leaves[index]))),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A page as large as there's room for, its corners a little round. What's made of it has
/// straight ones.
class _Lying extends StatelessWidget {
  const _Lying({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: bookPageSize.aspectRatio,
    child: DecoratedBox(
      decoration: const BoxDecoration(boxShadow: paperShadow),
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(3),
          right: Radius.circular(8),
        ),
        child: FittedBox(child: child),
      ),
    ),
  );
}
