import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../sound_piece.dart';

/// What can be heard with something that's in the feed: of which of its pages (0 for what was
/// made live), and whether that's all of it or only [excerpts].
typedef SharedSound = ({int page, bool excerpts, List<SoundPiece> pieces});

final heardWithProvider = FutureProvider.autoDispose.family<List<SharedSound>, String>((
  ref,
  creation,
) async {
  final answer = await ref.watch(snailogApiProvider).sound.soundHeardRetrieve(creation: creation);
  return [
    for (final sound in answer.sounds)
      (
        page: sound.page,
        excerpts: sound.heard.toJson() != 'full',
        pieces: () {
          final levels = base64Decode(sound.levels);
          final about = aboutLive(creation);
          final files = <String, SoundPiece>{};
          final out = <SoundPiece>[];
          var before = 0;
          for (final part in sound.parts) {
            final file = files[part.file] ??= SoundPiece(
              id: part.file,
              about: about,
              began: 0,
              // As loud as all of it, not each by itself.
              levels: levels,
              source: Uri.parse(part.url),
            );
            out.add(
              SoundPiece(
                id: '${part.file}@${part.at}',
                about: about,
                began: part.began,
                ms: part.ms,
                levels: SoundPiece.levelsIn(levels, before, before + part.ms),
                whole: file,
                offset: part.at,
              ),
            );
            before += part.ms;
          }
          return out;
        }(),
      ),
  ];
});
