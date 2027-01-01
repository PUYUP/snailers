/// Reading what someone wrote by hand, on the phone itself: nothing of it goes anywhere.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../i18n/tr.dart';
import 'hand.dart';
import 'things.dart';

/// What it takes to read a language.
enum HandModel {
  /// On this phone.
  here,

  /// It's to be fetched once.
  missing,

  /// This phone can't read handwriting, or not in this language.
  never,
}

/// The phone's own reader of handwriting.
class HandReader extends ChangeNotifier {
  static const _line = MethodChannel('snailog/hand');

  /// How much there is to fetch, in MB.
  static const megabytes = 20;

  HandModel? _model;
  AppLanguage? _of;

  /// Null until it's known.
  HandModel? get model => _of == appLanguage ? _model : null;

  /// It's on its way.
  bool get isComing => _coming != null;
  Future<bool>? _coming;

  /// The language of the app, as the reader calls it: most write what they plan in that one.
  static String get tag => switch (appLanguage) {
    AppLanguage.english => 'en-US',
    AppLanguage.indonesian => 'id',
    AppLanguage.malay => 'ms',
    AppLanguage.japanese => 'ja',
    AppLanguage.korean => 'ko',
    AppLanguage.chinese => 'zh-Hant-TW',
    AppLanguage.thai => 'th',
    AppLanguage.german => 'de',
    AppLanguage.french => 'fr',
    AppLanguage.spanish => 'es',
    AppLanguage.portuguese => 'pt',
    AppLanguage.italian => 'it',
    AppLanguage.polish => 'pl',
  };

  Future<HandModel> look() async {
    final of = appLanguage;
    HandModel model;
    try {
      model =
          HandModel.values.asNameMap()[await _line.invokeMethod<String>('model', {'tag': tag})] ??
          HandModel.never;
    } on MissingPluginException {
      model = HandModel.never;
    } on PlatformException catch (error) {
      debugPrint('hand: $error');
      model = HandModel.never;
    }
    _of = of;
    if (_model != model) {
      _model = model;
      notifyListeners();
    }
    return model;
  }

  /// Fetches what it takes: quietly over Wi-Fi only, or with [now] over any line. Whether it's
  /// here then.
  Future<bool> fetch({bool now = false}) async {
    if (_coming case final coming? when !now) return coming;
    final work = _fetch(now).whenComplete(() {
      _coming = null;
      notifyListeners();
    });
    _coming = work;
    notifyListeners();
    return work;
  }

  Future<bool> _fetch(bool now) async {
    try {
      await _line.invokeMethod<void>('fetch', {'tag': tag, 'now': now});
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      debugPrint('hand: not fetched: $error');
      return false;
    }
    return await look() == HandModel.here;
  }

  /// What [row] can say, the likeliest first; nothing when it can't be read. [before] is what
  /// the rows above it say.
  Future<List<String>> read(List<Stroke> row, {String before = ''}) async {
    final lines = [
      for (final one in row)
        if (isRead(one)) one,
    ];
    if (lines.isEmpty || (model ?? await look()) != HandModel.here) return const [];
    try {
      final all = await _line.invokeListMethod<String>('read', {
        'tag': tag,
        'high': Hand.high,
        'wide': Hand.widthOf(lines),
        'before': before.length <= 20 ? before : before.substring(before.length - 20),
        'strokes': [
          for (final one in lines)
            Float64List.fromList([
              // As it was written, not only the corners of it.
              for (final point in Hand.full(one).points) ...[point.dx, point.dy],
            ]),
        ],
      });
      return [
        for (final one in all ?? const <String>[])
          if (one.trim().isNotEmpty) one.trim(),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException catch (error) {
      debugPrint('hand: not read: $error');
      return const [];
    }
  }

  /// What's marked with a marker says nothing.
  static bool isRead(Stroke one) => one.nib != Nib.marker;

  /// Of [found] the one to take, where somebody put right what was read before.
  static String best(List<String> found, {String said = ''}) =>
      (said.isEmpty ? null : found.where((one) => one.startsWith(said)).firstOrNull) ??
      found.firstOrNull ??
      '';

  /// All of [hand], row by row; null when some of it can't be read.
  Future<String?> readAll(Hand hand) async {
    final rows = <String>[];
    for (final row in hand.rows) {
      if (!row.any(isRead)) {
        rows.add('');
        continue;
      }
      final found = await read(row, before: rows.lastOrNull ?? '');
      if (found.isEmpty) return null;
      rows.add(found.first);
    }
    return rows.join('\n').trimRight();
  }
}

final handReaderProvider = Provider<HandReader>((ref) {
  final reader = HandReader();
  ref.onDispose(reader.dispose);
  return reader;
});
