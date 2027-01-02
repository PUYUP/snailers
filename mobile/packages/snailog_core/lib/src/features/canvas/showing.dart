import 'dart:convert';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/foundation.dart' show debugPrint, listEquals;

import 'package:snailog_api/api_v1.dart' show Author, VisibilityEnum;

import '../../core/network/photo_upload.dart' show jpegOf;
import '../../core/uuid.dart';
import 'plan_page.dart' show forOthers;
import 'recording.dart' show Recordings;
import 'rolls.dart' show ownWashi;
import 'shelf.dart';
import 'things.dart';
import 'used.dart';
import '../../core/json.dart';

/// Pages of a journal that others see: the pages themselves and a few words, nothing else. What
/// others see are pictures of them, made here and brought to the server with the other
/// pictures of the journal; the server does the rest (`apps/journal/showing.py`).
extension Showing on Shelf {
  /// The first page of the post that [page] goes with, if it's not a first one itself.
  String? hostOf(String page) => posts.entries
      .where((one) => one.value.more.any((other) => other.page == page) && !isInBin(one.key))
      .firstOrNull
      ?.key;

  /// The post [page] is in, by itself or with others.
  Post? postWith(String page) => posts[hostOf(page) ?? page];

  /// Who [page] is for; they see it once it was shown, too.
  VisibilityEnum sightOf(String page) => postWith(page)?.sight ?? VisibilityEnum.private;

  /// Who can see [page]; [people] when they're chosen. What was said about it stays for when
  /// others see it again.
  Future<void> letSee(String page, VisibilityEnum sight, {List<Author>? people}) =>
      post(page, (posts[page] ?? const Post()).but(sight: sight, people: people));

  /// To whom it's for with [page] and the pages in [more], or other words for one that's there.
  Future<void> showPage(
    String page, {
    required String words,
    required List<String> tags,
    List<String>? more,
    bool? making,
    bool? unlisted,
    bool now = true,
  }) {
    final post = posts[page] ?? const Post();
    for (final one in more ?? const <String>[]) {
      posts.remove(one); // it was going to be one by itself
    }
    return this.post(
      page,
      post.but(
        sight: post.isForOthers ? null : VisibilityEnum.public,
        words: words,
        tags: tags,
        creation: post.creation ?? (now ? newUuid() : null),
        making: making,
        unlisted: unlisted,
        used: unlisted ?? false ? const [] : null,
        more: more == null
            ? null
            : [
                for (final one in more)
                  (page: one, photo: post.more.where((old) => old.page == one).firstOrNull?.photo),
              ],
      ),
    );
  }

  /// Makes what others see of every post the way its pages are now. Only those that were
  /// written since are read, and none while a page is in hand: that's drawing enough for a
  /// phone.
  Future<void> renewAll() {
    showAgain = true;
    return showing ??= _renewAll().whenComplete(() => showing = null);
  }

  Future<void> _renewAll() async {
    final done = shownOf ??= await _readShown();
    var changed = false;
    while (showAgain) {
      showAgain = false;
      if (!posts.values.any((post) => post.isShown)) break;
      final sizes = {
        for (final book in books)
          for (final page in book.pages) page: book.size,
      };
      // Changed washi or paper can be on any page.
      final own = _markOf([
        for (final one in papers) one.toJson(),
        for (final one in washi) one.toJson(),
      ]);
      for (final page in [...posts.keys]) {
        final (post, size) = (posts[page], sizes[page]);
        if (post == null || !post.isShown || size == null) continue;
        final pages = [page, for (final other in post.more) other.page];
        if (pages.any(strange.contains) || pages.any(coming.contains)) continue;
        final times = [own, for (final one in pages) changedAt(one)];
        final now = _madeOf(times, post);
        if (done[page] == now || notShown[page] == (now, arrived.value)) continue;
        if (inHand || !isOpen) {
          showAgain = false;
          break;
        }
        if (await renewShown(page, size)) {
          changed = true;
          if (posts[page] case final post?) done[page] = _madeOf(times, post);
        } else {
          notShown[page] = (now, arrived.value);
        }
      }
    }
    final before = done.length;
    done.removeWhere((page, _) => !posts.containsKey(page));
    if (!changed && done.length == before) return;
    try {
      await shownFile.writeAsString(jsonEncode(done), flush: true);
    } on Object catch (error) {
      debugPrint('journal: not kept what was shown: $error'); // looked at again the next time
    }
  }

  static String _madeOf(List<Object?> times, Post post) =>
      [...times, post.making, post.unlisted, ...post.names].join(' ');

  Future<Map<String, String>> _readShown() async {
    try {
      return (jsonOf(await shownFile.readAsBytes()) as Map<String, Object?>).cast();
    } on Object {
      return {};
    }
  }

  static String _markOf(Object? json) =>
      sha1.convert(utf8.encode(jsonEncode(json))).toString().substring(0, 12);

  /// Makes the pictures others see of the post that begins with [page] the way its pages are
  /// now. Whether they are: false while something on one is still on its way to this phone.
  Future<bool> renewShown(String page, BookSize size) async {
    final post = posts[page];
    if (post == null || !post.isShown) return true;
    final had = post.names;
    final names = <String>[];
    final layouts = <Map<String, Object?>?>[];
    final used = <List<Map<String, Object?>>>[];
    final first = size;
    for (final one in [page, for (final other in post.more) other.page]) {
      // One that went along can be in another journal by now.
      final size = bookOf(one)?.size ?? first;
      // What's from other planners is for nobody else.
      final leaf = forOthers(await read(one));
      if (one == page && leaf.isEmpty) return true;
      if (post.making && !leaf.isEmpty && recordedUntil(one) == null) {
        await recordAsItIs(one, leaf, size);
        await save(); // and off to the server
      }
      // What one made oneself can look otherwise later, with nothing else done to the page.
      final own = [
        ?photoPapers[leaf.paper.photo]?.toJson(),
        for (final roll in leaf.tape.keys) ?ownWashi[roll]?.toJson(),
      ];
      final said = 'v4 ${leaf.text}${own.isEmpty ? '' : jsonEncode(own)}';
      final mark = sha1.convert(utf8.encode(said)).toString().substring(0, 12);
      final name = '${Post.mark}${page}_$mark';
      names.add(name);
      layouts.add(layoutOf(leaf, size));
      if (!post.unlisted) {
        final all = [...(await useOf(one)).used.take(Swatches.most)];
        used.add([for (final one in all) one.toJson()]);
        if (!had.contains(name) || post.used.isEmpty) {
          final (picture, :whole) = await thumbs.swatches(all);
          try {
            if (!whole) return false;
            final png = await picture.toByteData(format: ui.ImageByteFormat.png);
            await keepPicture('$name${Post.swatches}', png!.buffer.asUint8List());
          } finally {
            picture.dispose();
          }
        }
      }
      if (had.contains(name)) continue;
      final (picture, :whole) = await thumbs.draw(one, size, 1600, others: true);
      try {
        if (!whole) return false;
        await keepPicture(name, await jpegOf(picture, 2400));
        await keepPicture('$name${Post.small}', await jpegOf(picture, 900));
      } finally {
        picture.dispose();
      }
    }
    if (listEquals(names, had) && post.used.isNotEmpty != post.unlisted) return true;
    // Torn out, made private, or with other pages in the meantime: then once more.
    final now = posts[page];
    if (now == null || !now.isShown) return true;
    if (now.making != post.making ||
        now.unlisted != post.unlisted ||
        !listEquals(now.more, post.more)) {
      return false;
    }
    await this.post(
      page,
      now.but(
        photo: names.first,
        more: [
          for (final (index, one) in now.more.indexed) (page: one.page, photo: names[index + 1]),
        ],
        layouts: layouts,
        used: used,
      ),
    );
    return true;
  }
}

/// All that's kept of a frame, here and on the server.
const _box = {'kind', 'id', 'pose', 'size', 'form', 'corner', 'drawn'};

/// Where there's something on [leaf], as empty frames: nothing of what it is, or says. Null
/// when there's nothing to copy.
Map<String, Object?>? layoutOf(Leaf leaf, BookSize size) {
  final frames = [
    for (final thing in leaf.things)
      ?switch (thing) {
        // What was cut out of one was only laid there: the place is that of the photo.
        Photo(piece: _?) => null,
        Photo(:final id, :final pose, :final size) => Frame(id: id, pose: pose, size: size),
        final Frame frame => Frame(
          id: frame.id,
          pose: frame.pose,
          size: frame.size,
          form: frame.form,
          drawn: frame.drawn,
          corner: frame.corner,
          square: frame.square,
        ),
        Words(:final id, :final text, :final pose, :final size) when text.trim().isNotEmpty =>
          Frame(id: id, pose: pose, size: size, corner: 0.8),
        _ => null,
      },
  ];
  return frames.isEmpty
      ? null
      : {
          'width': size.width,
          'height': size.height,
          'things': [
            for (final one in frames.take(200))
              one.toJson()..removeWhere((key, _) => !_box.contains(key)),
          ],
        };
}
