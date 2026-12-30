import 'package:snailog_core/src/features/canvas/shelf.dart';

extension Tearing on Shelf {
  /// A page through the bin and gone for good.
  Future<void> tear(String page) async {
    await throwPages([page]);
    await burn([...bin.where((book) => book.pages.contains(page))]);
  }
}
