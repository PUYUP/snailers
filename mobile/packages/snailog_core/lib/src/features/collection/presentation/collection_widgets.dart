import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/net_picture.dart';
import '../../../ui/say.dart';
import '../../canvas/coming_back.dart';
import '../../canvas/recall.dart' show OnPaper;
import '../../kept/kept_bar.dart' show NotSentYet;
import 'edit_creation_materials.dart' show UsedMaterial;
import 'labels.dart';
import '../../../i18n/tr.dart';

/// Photos keep their own proportions, within reason: a panorama or a long screenshot is
/// trimmed so it doesn't break up the page.
double printRatio(double? aspectRatio) => (aspectRatio ?? 1).clamp(3 / 4, 4 / 3);

/// A photo printed on paper with a white border, filling its box. Without a photo: the
/// kind's icon on a card in the kind's colour.
class ItemThumb extends StatelessWidget {
  const ItemThumb({
    required this.photoUrl,
    required this.kind,
    this.iconSize = 28,
    this.radius = 14,
    this.fit = BoxFit.cover,
    super.key,
  });

  final String? photoUrl;
  final KindEnum kind;
  final double iconSize;
  final double radius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: kind.tint.of(context),
      child: Center(
        child: Icon(kind.icon, size: iconSize, color: const Color(0xFF2B211B)),
      ),
    );
    final url = photoUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url == null
          ? placeholder
          : Image(
              image: netPicture(context, url),
              fit: fit,
              errorBuilder: (_, _, _) => placeholder,
              frameBuilder: (_, child, frame, sync) =>
                  sync || frame != null ? child : ColoredBox(color: kind.tint.of(context)),
            ),
    );
  }
}

/// Photos side by side, one at a time: swiped, or dragged with a mouse.
class PhotoPages extends StatelessWidget {
  const PhotoPages({
    required this.count,
    required this.onChanged,
    required this.builder,
    this.controller,
    super.key,
  });

  final PageController? controller;
  final int count;
  final ValueChanged<int> onChanged;
  final IndexedWidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context)
        .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
    child: PageView.builder(
      // Nothing to turn to: a swipe is for what's around it.
      physics: count < 2 ? const NeverScrollableScrollPhysics() : null,
      controller: controller,
      itemCount: count,
      clipBehavior: Clip.none,
      onPageChanged: onChanged,
      itemBuilder: builder,
    ),
  );
}

/// Which of the photos is showing, "3 / 12", readable on any photo.
class PhotoCount extends StatelessWidget {
  const PhotoCount({required this.page, required this.count, super.key});

  /// From 0.
  final int page;
  final int count;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const ShapeDecoration(color: Color(0xB3241D18), shape: StadiumBorder()),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Text(
        '${page + 1} / $count',
        semanticsLabel: tr('Photo {x} of {count}', {'x': page + 1, 'count': count}),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

/// A photo in its own shape (clamped between 3:4 and 4:3), with rounded corners.
class PhotoPrint extends StatelessWidget {
  const PhotoPrint({
    required this.photoUrl,
    required this.kind,
    required this.aspectRatio,
    super.key,
  });

  final String? photoUrl;
  final KindEnum kind;

  /// Width / height of the photo; null without one.
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: printRatio(aspectRatio),
    child: ItemThumb(photoUrl: photoUrl, kind: kind, iconSize: 40),
  );
}

class ItemCard extends StatelessWidget {
  const ItemCard({required this.item, required this.onTap, super.key});

  final Item item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              PhotoPrint(
                photoUrl: item.coverPhoto,
                kind: item.kind,
                aspectRatio: item.coverAspectRatio?.toDouble(),
              ),
              if (_PhotoLabel.of(item) case final label?)
                Positioned(
                  left: 4,
                  right: -6,
                  bottom: -8,
                  child: Align(
                    alignment: Alignment.bottomRight,
                    heightFactor: 1,
                    // Large letters are as large as the photo is wide.
                    child: FittedBox(fit: BoxFit.scaleDown, child: label),
                  ),
                ),
              Positioned(left: -4, top: -4, child: NotSentYet(item: item.id)),
              // Below that, and clear of the label at the other side.
              if (item.kind == KindEnum.creation)
                Positioned(left: 0, right: 0, top: 30, child: _BackOn(item.id)),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            item.name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(fontSize: 16, height: 1.2),
          ),
          const SizedBox(height: 2),
          Text(
            [stockSummary(item), if (item.daysLeft case final days?) aboutDays(days)].join(' · '),
            maxLines: 1,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// The day a journal on paper comes back, if it does.
class _BackOn extends ConsumerWidget {
  const _BackOn(this.item);

  final String item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final back = ref.watch(comingBackProvider.select((all) => all?.on(OnPaper.page(item))));
    return back == null
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.centerLeft,
            child: RecallSign(day: back.day, waits: back.waits),
          );
  }
}

/// The one thing to know at a glance, on a label stuck to the photo: how often a material
/// or tool was used in all, or that a creation was made live.
class _PhotoLabel extends StatelessWidget {
  const _PhotoLabel(this.text, {this.color, this.icon, this.semantics});

  /// Null when there's nothing to tell: an ordinary creation, or something only wished for.
  static Widget? of(Item item) {
    if (item.kind == KindEnum.creation) {
      if (item.liveSessionId == null) return null;
      return _PhotoLabel(
        // A draft may still be going, or was never finished.
        item.publishedAt == null ? tr('Started live') : tr('Made live'),
        color: AppTheme.rose,
        icon: Icons.radio_button_checked,
      );
    }
    if (item.status == StatusEnum.wanted) return null;
    final times = item.timesUsed;
    if (times == 0) return _PhotoLabel(tr('Not used yet'));
    return _PhotoLabel(
      tr('Used {times}×', {'times': times}),
      color: AppTheme.butter,
      semantics: UsedMaterial.times(times),
    );
  }

  final String text;

  /// Of the paper; quiet without one.
  final Color? color;
  final IconData? icon;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final paper = color;
    return Transform.rotate(
      angle: -4 * math.pi / 180,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: paper == null
              ? theme.colorScheme.surfaceContainerHighest
              : AppTheme.lit(context, paper),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.colorScheme.surface, width: 2),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon case final icon?) ...[
                Icon(icon, size: 14, color: const Color(0xFFB3382C)),
                const SizedBox(width: 5),
              ],
              Text(
                text,
                semanticsLabel: semantics,
                style: theme.textTheme.labelMedium?.copyWith(
                  // The label stays light in the dark.
                  color: paper == null ? theme.colorScheme.onSurfaceVariant : AppTheme.ink,
                  fontWeight: paper == null ? FontWeight.w600 : FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Heading above a group, with an optional action on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {this.action, super.key});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 36, bottom: 10),
      child: Row(
        children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
          ?action,
        ],
      ),
    );
  }
}

/// A quiet, centered message for empty lists and errors.
class QuietMessage extends StatelessWidget {
  const QuietMessage({required this.title, this.body, this.action, super.key});

  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.inbox_outlined, size: 56, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
          if (body case final body?) ...[
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (action case final action?) ...[const SizedBox(height: 24), action],
        ],
      ),
    );
  }
}

/// What an [AsyncValue] has to show: its data (also what was there before, while it's asked
/// for again or when that didn't work), the error with a way to try again, or a spinner.
class AsyncSection<T> extends StatelessWidget {
  const AsyncSection({
    required this.value,
    required this.onRetry,
    required this.builder,
    super.key,
  });

  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    if (value.hasValue) return builder(value.value as T);
    if (value.error case final error?) return CouldNotLoad(error: error, onRetry: onRetry);
    return const Padding(
      padding: EdgeInsets.all(48),
      child: Center(
        child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6)),
      ),
    );
  }
}

/// Says why something isn't there. Without a connection it asks again by itself, less and
/// less often, so the page is there once the phone is back online.
class CouldNotLoad extends StatefulWidget {
  const CouldNotLoad({required this.error, required this.onRetry, super.key});

  final Object error;
  final VoidCallback onRetry;

  @override
  State<CouldNotLoad> createState() => _CouldNotLoadState();
}

class _CouldNotLoadState extends State<CouldNotLoad> {
  Timer? _again;
  int _tries = 0;

  /// They tapped "Try again", and there's no answer yet.
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _wait();
  }

  @override
  void didUpdateWidget(CouldNotLoad old) {
    super.didUpdateWidget(old);
    if (identical(old.error, widget.error)) return;
    _asking = false;
    _tries++;
    _wait();
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  void _wait() {
    _again?.cancel();
    if (!mayPass(widget.error) || _tries > 8) return;
    _again = Timer(Duration(seconds: math.min(60, 4 << _tries)), () {
      if (!mounted) return;
      // Not for a page under another one.
      TickerMode.valuesOf(context).enabled ? widget.onRetry() : _wait();
    });
  }

  void _ask() {
    setState(() {
      _asking = true;
      _tries = 0;
    });
    widget.onRetry();
  }

  @override
  Widget build(BuildContext context) => QuietMessage(
    title: tr('Couldn\'t load this'),
    body: describeApiError(widget.error),
    action: _asking
        ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6))
        : OutlinedButton(onPressed: _ask, child: Text(tr('Try again'))),
  );
}

/// Runs a write and reports failure in a snackbar (over the sheet, if one is open). Returns
/// whether it succeeded.
Future<bool> runAction(BuildContext context, Future<void> Function() action) async {
  final tell = voiceOf(context);
  try {
    await action();
    return true;
  } on Object catch (error) {
    tell(describeApiError(error));
    return false;
  }
}

/// A photo that came too late: Android closes the app at times to make room for the camera, and
/// it starts anew after it. Offered until there's another one.
XFile? _late;

Future<XFile?> latePhoto() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    final lost = await ImagePicker().retrieveLostData();
    if (!lost.isEmpty) _late = lost.files?.firstOrNull ?? lost.file ?? _late;
  } on Object catch (error) {
    debugPrint('No late photo: $error');
  }
  return _late;
}

/// It's where it belongs now.
void latePhotoUsed() => _late = null;

/// Asks camera or library, then picks one photo (null when cancelled).
Future<XFile?> pickItemPhoto(BuildContext context) async => (await pickPhotos(context)).firstOrNull;

/// The same for one of oneself: the camera starts at the front.
Future<XFile?> pickPortrait(BuildContext context) async =>
    (await pickPhotos(context, wide: 1200, camera: CameraDevice.front)).firstOrNull;

/// The same for up to [most] at once from the library.
Future<List<XFile>> pickPhotos(
  BuildContext context, {
  int most = 1,
  double wide = 2400,
  CameraDevice camera = CameraDevice.rear,
}) async {
  final late = await latePhoto();
  if (!context.mounted) return const [];
  var chosen = false;
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (late != null)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(late.path),
                  width: 44,
                  height: 44,
                  cacheWidth: 132,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.image_outlined),
                ),
              ),
              title: Text(tr('The photo you just took')),
              onTap: () {
                chosen = true;
                Navigator.pop(context);
              },
            ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(tr('Take a photo')),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(tr('Choose from library')),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
  if (chosen) {
    latePhotoUsed();
    return [?late];
  }
  if (source == null || !context.mounted) return const [];
  final photos = source == ImageSource.gallery && most > 1
      ? await _photosFrom(context, most)
      : [?await photoFrom(context, source, most: wide, camera: camera)];
  if (photos.isNotEmpty) latePhotoUsed();
  return photos;
}

/// A photo from the camera or the library. Null when none was chosen, and when the phone doesn't
/// give one: then it's said why.
Future<XFile?> photoFrom(
  BuildContext context,
  ImageSource source, {
  double most = 2400,
  CameraDevice camera = CameraDevice.rear,
}) => _orWhyNot(
  context,
  () => ImagePicker().pickImage(
    source: source,
    maxWidth: most,
    imageQuality: 88,
    preferredCameraDevice: camera,
  ),
);

/// Up to [most] of them from the library. A phone that doesn't know of a limit can give more.
Future<List<XFile>> _photosFrom(BuildContext context, int most) async {
  final photos = await _orWhyNot(
    context,
    () => ImagePicker().pickMultiImage(maxWidth: 2400, imageQuality: 88, limit: most),
  );
  return [...?photos?.take(most)];
}

Future<T?> _orWhyNot<T>(BuildContext context, Future<T?> Function() pick) async {
  final tell = voiceOf(context);
  try {
    return await pick();
  } on PlatformException catch (error) {
    debugPrint('No photo: ${error.code} ${error.message}');
    switch (error.code) {
      case 'camera_access_denied' || 'camera_access_restricted':
        tell(tr('Allow the camera for this app to take a photo.'));
      case 'no_available_camera':
        tell(tr('The camera isn’t available here.'));
      case 'already_active' || 'multiple_request':
        break; // tapped twice: the first one is on
      default:
        tell(tr('This photo can’t be opened.'));
    }
    return null;
  }
}
