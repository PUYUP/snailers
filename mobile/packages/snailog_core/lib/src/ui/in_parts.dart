import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../i18n/tr.dart';

/// Rows in the middle of a page, however many there are: the first of them, and more on
/// asking. A page with hundreds of them would be slow to open and long to scroll past.
class InParts extends StatefulWidget {
  const InParts({
    required this.count,
    required this.builder,
    this.first = 12,
    this.more = 24,
    this.atLeast = 0,
    super.key,
  });

  /// How many there are in all.
  final int count;

  /// The first [shown] of them.
  final Widget Function(BuildContext context, int shown) builder;
  final int first;

  /// How many are added each time.
  final int more;

  /// So far down that the one they came for is among them.
  final int atLeast;

  @override
  State<InParts> createState() => _InPartsState();
}

class _InPartsState extends State<InParts> {
  late int _asked = widget.first;

  @override
  Widget build(BuildContext context) {
    final wanted = math.max(_asked, widget.atLeast);
    // A button for the last two or three would take as much room as they do.
    final shown = widget.count - wanted <= 3 ? widget.count : wanted;
    final rows = widget.builder(context, shown);
    if (shown == widget.count) return rows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        rows,
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _asked = shown + widget.more),
            child: Text('${tr('Show more')} (${widget.count - shown})'),
          ),
        ),
      ],
    );
  }
}
