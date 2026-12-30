import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show CancelToken, DioException, DioExceptionType;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;

import '../../core/phone.dart';
import '../../i18n/tr.dart';
import '../../ui/say.dart';
import '../live/application/live_providers.dart' show liveActionsProvider;
import '../sound/cloud/cloud.dart' show keepsSoundProvider, soundPlanIsThereProvider;
import '../sound/cloud/where_it_is.dart' show seeSoundPlan;
import '../sound/sound_piece.dart' show SoundKind;
import 'cloud/video_cloud.dart';
import 'footage.dart';
import 'video_cover_page.dart';
import 'video_piece.dart';
import 'video_store.dart';

/// What can be done with a video, the same wherever it's shown.
class VideoMenu extends ConsumerWidget {
  const VideoMenu(this.take, {this.published = false, this.onLeave, this.color, super.key});

  final VideoTake take;

  /// What was made with it is there for others to see: then it can have another cover.
  final bool published;

  /// Before another page is opened over this one.
  final VoidCallback? onLeave;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final may = ref.watch(keepsSoundProvider);
    final offers =
        take.about.kind == SoundKind.live &&
        ref.watch(soundPlanIsThereProvider) &&
        !take.inCloud &&
        !(take.goesToCloud && may);
    return PopupMenuButton<VoidCallback>(
      tooltip: tr('More'),
      iconColor: color,
      onSelected: (what) => what(),
      itemBuilder: (_) => [
        if (published)
          PopupMenuItem(
            value: () {
              onLeave?.call();
              unawaited(
                Navigator.of(context, rootNavigator: true).push(VideoCoverPage.route(take)),
              );
            },
            child: Text(tr('Choose the cover')),
          ),
        PopupMenuItem(
          value: () => unawaited(saveVideo(context, take)),
          child: Text(tr('Save to the gallery')),
        ),
        if (offers)
          PopupMenuItem(
            value: () {
              if (may) return unawaited(ref.read(videoCloudProvider.notifier).want(take));
              onLeave?.call();
              seeSoundPlan(context);
            },
            child: Text(tr('Keep it in the cloud too')),
          ),
        if (!take.isHere)
          PopupMenuItem(
            value: () => unawaited(_bring(context, take)),
            child: Text(tr('Keep it on this phone too')),
          ),
        PopupMenuItem(
          value: () => unawaited(removeVideo(context, take)),
          child: Text(tr('Delete')),
        ),
      ],
    );
  }
}

/// How far something is, which can be stopped.
class _Goes extends StatelessWidget {
  const _Goes(this.says, {required this.part, required this.onStop});

  final String says;

  /// 0 to 1; null while that can't be said.
  final ValueNotifier<double?> part;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      content: ValueListenableBuilder(
        valueListenable: part,
        builder: (context, part, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            Text(part == null ? says : '$says ${(part * 100).round()}%'),
            LinearProgressIndicator(
              value: part,
              minHeight: 8,
              borderRadius: BorderRadius.circular(6),
            ),
          ],
        ),
      ),
      actions: [
        if (onStop case final stop?) TextButton(onPressed: stop, child: Text(tr('Cancel'))),
      ],
    ),
  );
}

/// Shows how far [what] is, over everything, until it's done.
Future<T> _shown<T>(
  BuildContext context,
  String says,
  Future<T> Function(ValueNotifier<double?> part) what, {
  VoidCallback? onStop,
}) async {
  final part = ValueNotifier<double?>(null);
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Goes(says, part: part, onStop: onStop),
  );
  unawaited(navigator.push(route));
  try {
    return await what(part);
  } finally {
    if (route.isActive) navigator.removeRoute(route);
    unawaited(route.completed.whenComplete(part.dispose));
  }
}

/// False when they didn't want to wait for it.
Future<bool> _fetched(BuildContext context, ProviderContainer all, VideoTake take) async {
  final cancel = CancelToken();
  try {
    await _shown(
      context,
      tr('Getting it from the cloud…'),
      (part) => all
          .read(videoCloudProvider.notifier)
          .bring(take, cancel: cancel, onProgress: (sofar) => part.value = sofar),
      onStop: cancel.cancel,
    );
    return true;
  } on DioException catch (error) {
    if (error.type == DioExceptionType.cancel) return false;
    rethrow;
  }
}

Future<void> _bring(BuildContext context, VideoTake take) async {
  final (tell, all) = (voiceOf(context), ProviderScope.containerOf(context, listen: false));
  try {
    if (await _fetched(context, all, take)) tell(tr('It’s on this phone now.'));
  } on Object catch (error) {
    debugPrint('Video: $error');
    tell(tr('That didn’t work. Try again in a moment.'));
  }
}

/// All of it as one mp4 in the gallery of the phone; or, where an app can't put it there by
/// itself, handed on to where they want it.
Future<void> saveVideo(BuildContext context, VideoTake take) async {
  final (tell, all) = (voiceOf(context), ProviderScope.containerOf(context, listen: false));
  final box = context.findRenderObject() as RenderBox?;
  final from = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  final footage = all.read(footageProvider);
  Directory? folder;
  try {
    final free = (await all.read(phoneProvider).state()).free;
    final needs = take.bytes * (take.isHere ? 1 : 2) + 200 * 1000 * 1000;
    if (free != null && free < needs) {
      return tell(tr('There’s not enough room on this phone for that.'));
    }
    if (!context.mounted) return;
    if (!take.isHere) {
      if (!await _fetched(context, all, take) || !context.mounted) return;
    }
    final store = await all.read(videoStoreProvider.future);
    final pieces = [
      for (final piece in take.pieces)
        if (await store.file(piece.id) case final file when file.existsSync()) file,
    ];
    folder = await (await getTemporaryDirectory()).createTemp('video');
    final at = take.at.toIso8601String();
    final name = 'snailog ${at.substring(0, 10)} ${at.substring(11, 16).replaceAll(':', '.')}';
    final out = File('${folder.path}/$name.mp4');
    if (!context.mounted) return;
    final there = await _shown(
      context,
      tr('Saving the video…'),
      (part) => footage.join(
        pieces,
        name: name,
        to: out,
        onProgress: (percent) => part.value = percent / 100,
      ),
      onStop: () => unawaited(footage.stop()),
    );
    if (there) return tell(tr('It’s in your gallery now, in the folder snailog.'));
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(out.path, mimeType: 'video/mp4')],
        sharePositionOrigin: from,
      ),
    );
  } on FootageStopped {
    // They said so.
  } on Object catch (error) {
    debugPrint('Video: $error');
    tell(tr('Couldn’t save the video. Try again.'));
  } finally {
    await folder?.delete(recursive: true).then((_) {}, onError: (_) {});
  }
}

enum _From { here, cloud, everywhere }

/// Deletes it when they're sure of it: everywhere; or only from here, or from the cloud, when it's
/// in both.
Future<void> removeVideo(BuildContext context, VideoTake take) async {
  final all = ProviderScope.containerOf(context, listen: false);
  final both = take.isHere && take.inCloud;
  final from = await showDialog<_From>(
    context: context,
    builder: (context) {
      TextButton button(_From from, String label) => TextButton(
        style: from == _From.everywhere
            ? TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error)
            : null,
        onPressed: () => Navigator.pop(context, from),
        child: Text(label),
      );
      return AlertDialog(
        title: Text(tr('Delete this video?')),
        content: Text(
          both
              ? tr('This video is on this phone and in the cloud. Your photos and notes stay.')
              : take.partInCloud
              ? tr(
                  'This video is in the cloud, and gone for good then. Your photos and notes stay.',
                )
              : tr(
                  'This video is only on this phone, so it’s gone for good. Your photos and notes stay.',
                ),
        ),
        actionsOverflowButtonSpacing: 2,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          if (both) ...[
            button(_From.here, tr('Only from this phone')),
            button(_From.cloud, tr('Only from the cloud')),
            button(_From.everywhere, tr('Everywhere')),
          ] else
            button(_From.everywhere, tr('Delete')),
        ],
      );
    },
  );
  if (from == null) return;
  final cloud = all.read(videoCloudProvider.notifier);
  if (from == _From.here) return cloud.letGo(take);
  if (take.partInCloud || take.goesToCloud) await cloud.takeOut(take);
  if (from == _From.everywhere) await all.read(liveActionsProvider).removeVideo(take);
}
