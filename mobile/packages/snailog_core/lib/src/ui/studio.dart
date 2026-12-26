import 'package:material_ui/material_ui.dart';

import 'washi.dart';

/// Something being made, to look at, and on a sheet of paper below it what to make it with;
/// beside it on a wide window. The [preview] takes what the [tools] leave; on a screen lower
/// than [roomy] that's too little, and the page scrolls.
class StudioLayout extends StatelessWidget {
  const StudioLayout({
    required this.preview,
    required this.tools,
    this.roomy = 580,
    this.previewAtLeast = 340,
    super.key,
  });

  final Widget preview;
  final Widget tools;
  final double roomy;
  final double previewAtLeast;

  @override
  Widget build(BuildContext context) {
    final sheet = Theme.of(context).colorScheme.surfaceContainerLow;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 720) {
          return Row(
            children: [
              Expanded(child: preview),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(right: 24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: sheet,
                          borderRadius: BorderRadius.circular(32),
                          boxShadow: paperShadow,
                        ),
                        child: tools,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        final bottom = DecoratedBox(
          decoration: BoxDecoration(
            color: sheet,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          ),
          child: SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: tools),
            ),
          ),
        );
        if (box.maxHeight >= MediaQuery.textScalerOf(context).scale(roomy)) {
          return Column(
            children: [
              Expanded(child: preview),
              bottom,
            ],
          );
        }
        // Not a list: the preview has to stay there when it's scrolled out of sight.
        return SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(height: previewAtLeast, child: preview),
              bottom,
            ],
          ),
        );
      },
    );
  }
}
