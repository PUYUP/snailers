import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../../../core/network/photo_upload.dart';
import '../../../ui/unfinished.dart';
import '../presentation/words.dart' show WordsController;
import 'conversation.dart';

/// What a comment can hold; the server says no to more.
const longestComment = 500;
const mostPhotos = 4;

/// A photo of a comment that's being written.
class DraftPhoto {
  /// Null while it's being made ready.
  PreparedPhoto? ready;
}

/// A comment being written: its words and the photos that go with it. The bar under a page and
/// the screen it opens up to write on the same one.
class Draft extends ChangeNotifier {
  Draft(String text) : words = WordsController(text: text) {
    words.addListener(notifyListeners);
  }

  final WordsController words;
  final List<DraftPhoto> photos = [];
  bool _gone = false;

  /// As the server counts them.
  int get left => longestComment - words.text.trim().runes.length;
  int get room => mostPhotos - photos.length;

  bool get isEmpty => photos.isEmpty && words.text.trim().isEmpty;

  /// Whether it can be sent as it is.
  bool get isReady => !isEmpty && left >= 0 && photos.every((photo) => photo.ready != null);

  /// Throws [UnreadablePhoto] when it isn't one, after the others are in.
  Future<void> add(List<XFile> files, PhotoUploader uploader) async {
    Object? wrong;
    for (final file in files.take(room)) {
      final photo = DraftPhoto();
      photos.add(photo);
      notifyListeners();
      try {
        photo.ready = await uploader.prepare(await file.readAsBytes());
      } on Object catch (error) {
        photos.remove(photo);
        wrong = error;
      }
      if (_gone) return;
      notifyListeners();
    }
    if (wrong != null) throw wrong;
  }

  void remove(DraftPhoto photo) {
    photos.remove(photo);
    notifyListeners();
  }

  void clear() {
    photos.clear();
    words.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    words.dispose();
    super.dispose();
  }
}

/// What I began to write there. It's still there when I come back: for the words also when the
/// phone closed the app, for the photos as long as it's open.
final draftProvider = Provider.autoDispose.family<Draft, DraftPlace>((ref, place) {
  final unfinished = ref.watch(unfinishedProvider);
  final form = draftForm(place);
  String? kept(String form) => unfinished.take(form)?['text'] as String?;
  // One that failed is still to be seen where it was said, as long as the app is open.
  final failed = ref.read(conversationProvider(place.item)).sending.isNotEmpty;
  final draft = Draft(kept(form) ?? (failed ? null : kept(unsentForm(place))) ?? '');

  void keep() => draft.words.text.trim().isEmpty
      ? unfinished.forget(form)
      : unfinished.keep(form, {'text': draft.words.text});

  void Function()? stays;
  draft.addListener(() {
    if (draft.photos.isEmpty) {
      stays?.call();
      stays = null;
    } else {
      stays ??= ref.keepAlive().close;
    }
  });
  final leaves = AppLifecycleListener(onHide: keep);
  ref.onDispose(() {
    leaves.dispose();
    keep();
    draft.dispose();
  });
  return draft;
});
