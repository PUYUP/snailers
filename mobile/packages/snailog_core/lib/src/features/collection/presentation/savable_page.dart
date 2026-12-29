import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../ui/responsive.dart';
import '../../../ui/snail.dart';
import '../../../ui/washi.dart';
import '../../../i18n/tr.dart';
import '../../kept/kept_bar.dart';

/// Room at the end of a page so the bar covers nothing.
const saveBarRoom = 150.0;

/// Asks before throwing away what was filled in.
Future<bool> confirmLeave(BuildContext context, String lost) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Leave without saving?')),
        content: Text(lost),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Keep editing')),
          ),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Leave'))),
        ],
      ),
    ) ??
    false;

/// A page edited in place: a bar with Save slides up while there are changes, and leaving
/// with them asks first.
class SavablePage extends StatelessWidget {
  const SavablePage({
    required this.appBar,
    required this.edits,
    required this.changes,
    required this.busy,
    required this.onSave,
    required this.onDiscard,
    required this.child,
    super.key,
  });

  final PreferredSizeWidget appBar;

  /// Notifies while typing; [changes] is counted again, [child] isn't rebuilt.
  final Listenable edits;
  final int Function() changes;
  final bool busy;
  final VoidCallback onSave;
  final VoidCallback onDiscard;
  final Widget child;

  Future<void> _confirmLeave(BuildContext context) async {
    if (!await confirmLeave(context, tr('Your changes on this page will be lost.'))) return;
    onDiscard();
    // Popping is allowed once the page has rebuilt without changes.
    await WidgetsBinding.instance.endOfFrame;
    if (context.mounted) unawaited(Navigator.of(context).maybePop());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: edits,
    builder: (context, page) {
      final count = changes();
      return PopScope(
        canPop: count == 0,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !busy) unawaited(_confirmLeave(context));
        },
        child: Scaffold(
          appBar: appBar,
          body: Stack(
            children: [
              page!,
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: SafeArea(
                  top: false,
                  child: ReadableWidth(
                    child: _SaveBar(
                      changes: count,
                      busy: busy,
                      onSave: onSave,
                      onDiscard: onDiscard,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
    child: DottedPage(
      child: Column(
        children: [
          const KeptBar(),
          Expanded(
            child: SizedBox(width: double.infinity, child: child),
          ),
        ],
      ),
    ),
  );
}

/// Slides up once something changed. The snail on it gets further with every change.
class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.changes,
    required this.busy,
    required this.onSave,
    required this.onDiscard,
  });

  final int changes;
  final bool busy;
  final VoidCallback onSave;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final shown = changes > 0 || busy;
    return IgnorePointer(
      ignoring: !shown,
      child: ExcludeSemantics(
        excluding: !shown,
        child: AnimatedSlide(
          offset: Offset(0, shown ? 0 : 1.4),
          duration: still ? Duration.zero : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: AnimatedAlign(
                  alignment: Alignment(-1 + 2 * (changes - 1).clamp(0, 5) / 5, 1),
                  duration: still ? Duration.zero : const Duration(milliseconds: 900),
                  curve: Curves.easeInOut,
                  heightFactor: 1,
                  child: const ExcludeSemantics(child: Snail(width: 48)),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(32),
                  boxShadow: const [
                    BoxShadow(color: Color(0x334A3420), blurRadius: 28, offset: Offset(0, 9)),
                  ],
                ),
                // Above each other where the letters are large.
                child: OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.end,
                  children: [
                    Text(
                      changes == 1 ? tr('1 change') : tr('{changes} changes', {'changes': changes}),
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                          onPressed: busy ? null : onDiscard,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          child: Text(tr('Discard')),
                        ),
                        FilledButton(
                          onPressed: busy ? null : onSave,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(92, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 22),
                          ),
                          child: Text(busy ? tr('Saving…') : tr('Save')),
                        ),
                      ],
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
}
