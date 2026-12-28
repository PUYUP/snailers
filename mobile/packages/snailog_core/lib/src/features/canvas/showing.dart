import 'dart:convert';

import 'package:crypto/crypto.dart' show sha1;

import '../../core/network/photo_upload.dart' show jpegOf;
import '../../core/uuid.dart';
import 'shelf.dart';

/// Pages of a journal in the feed: the page itself and a few words, nothing else. What others
/// see is a picture of the page, made here and brought to the server with the other pictures
/// of the journal; the server does the rest (`apps/journal/showing.py`).
extension Showing on Shelf {
  /// Whether [page] is meant for others; it's in the feed once it was shown, too.
  bool isPublic(String page) => posts[page]?.public ?? false;

  /// Who can see [page]. What was said about it stays for when it's public again.
  Future<void> letSee(String page, {required bool everyone}) =>
      post(page, (posts[page] ?? const Post()).but(public: everyone));

  /// Into the feed with [page], or other words for one that's there.
  Future<void> showPage(String page, {required String words, required List<String> tags}) {
    final post = posts[page] ?? const Post();
    return this.post(
      page,
      post.but(public: true, words: words, tags: tags, creation: post.creation ?? newUuid()),
    );
  }

  /// Makes the picture of [page] others see the way the page is now. Whether it is: false
  /// while something on it is still on its way to this phone.
  Future<bool> renewShown(String page, BookSize size) async {
    if (posts[page] case final post? when post.isShown) {
      final leaf = await read(page);
      if (leaf.isEmpty) return true;
      final mark = sha1.convert(utf8.encode(jsonEncode(leaf.toJson()))).toString().substring(0, 12);
      final name = '${Post.mark}${page}_$mark';
      if (post.photo == name) return true;
      final (picture, :whole) = await thumbs.draw(page, size, 1600);
      try {
        if (!whole) return false;
        await stickerFile(name).writeAsBytes(await jpegOf(picture, 2400), flush: true);
        await stickerFile('$name${Post.small}')
            .writeAsBytes(await jpegOf(picture, 900), flush: true);
      } finally {
        picture.dispose();
      }
      // Torn out, or made private in the meantime.
      final now = posts[page];
      if (now == null || !now.isShown) return true;
      await this.post(page, now.but(photo: name));
    }
    return true;
  }
}
