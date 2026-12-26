import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../ui/washi.dart';
import 'book_choice.dart';
import 'book_page.dart';
import 'book_pages.dart';

/// A book of December and two pages from it, for someone who hasn't made one.
class BookSample extends StatelessWidget {
  const BookSample({super.key});

  @override
  Widget build(BuildContext context) {
    final creations = [
      _made('Neighbor cards', 'christmas', 20, 'Five cards, one evening, glue on everything.'),
      _made('Rain, second cup', 'cafe', 9, 'The bean stamp finally dried straight.'),
    ];
    final pages = layBook(
      context,
      span: (year: 2026, month: 12),
      creations: creations,
      choices: const BookChoices(numbers: false),
      maker: '',
    );
    return FittedBox(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ClosedBook(leaf: pages.first, width: 126),
            for (final (index, turn) in const [(2, 2.0), (3, -1.5)])
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Transform.rotate(
                  angle: turn * math.pi / 180,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(boxShadow: paperShadow),
                    child: SizedBox(
                      width: 108,
                      height: 153,
                      child: FittedBox(child: BookPageView(pages[index])),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

BookCreation _made(String name, String pack, int day, String story) => BookCreation(
  id: pack,
  name: name,
  description: story,
  pack: pack,
  private: false,
  publishedAt: DateTime(2026, 12, day, 12),
  minutes: 0,
  photos: const [],
  madeWith: const [],
  madeLive: false,
  moments: const [],
);
