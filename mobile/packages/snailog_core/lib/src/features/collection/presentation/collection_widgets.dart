import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData, AsyncError, AsyncValue;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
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
          : Image.network(
              url,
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
                Positioned(right: -6, bottom: -8, child: label),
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

/// Loading spinner, error with retry, or the data of an [AsyncValue].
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
    return switch (value) {
      AsyncData(:final value) => builder(value),
      AsyncError(:final error) => QuietMessage(
        title: tr('Couldn\'t load this'),
        body: describeApiError(error),
        action: OutlinedButton(onPressed: onRetry, child: Text(tr('Try again'))),
      ),
      _ => const Padding(
        padding: EdgeInsets.all(48),
        child: Center(
          child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6)),
        ),
      ),
    };
  }
}

/// Runs a write and reports failure in a snackbar. Returns whether it succeeded.
Future<bool> runAction(BuildContext context, Future<void> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    return true;
  } on Object catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(describeApiError(error))));
    return false;
  }
}

/// Asks camera or library, then picks one photo (null when cancelled).
Future<XFile?> pickItemPhoto(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
  if (source == null) return null;
  return ImagePicker().pickImage(source: source, maxWidth: 2400, imageQuality: 88);
}
