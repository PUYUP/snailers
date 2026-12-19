import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData, AsyncError, AsyncValue;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/snail.dart';
import 'labels.dart';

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
    this.border = 3,
    super.key,
  });

  final String? photoUrl;
  final KindEnum kind;
  final double iconSize;
  final double border;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: kind.tint,
      child: Center(
        child: Icon(kind.icon, size: iconSize, color: const Color(0xFF1F2A44)),
      ),
    );
    final url = photoUrl;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.print,
        borderRadius: BorderRadius.circular(3),
        boxShadow: const [BoxShadow(color: Color(0x381F2A44), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Padding(
        padding: EdgeInsets.all(border),
        child: url == null
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
                frameBuilder: (_, child, frame, sync) =>
                    sync || frame != null ? child : ColoredBox(color: kind.tint),
              ),
      ),
    );
  }
}

/// A print laid on the page by hand: in the photo's own shape, a little askew.
class PhotoPrint extends StatelessWidget {
  const PhotoPrint({
    required this.photoUrl,
    required this.kind,
    required this.aspectRatio,
    this.seed = 0,
    this.border = 6,
    super.key,
  });

  final String? photoUrl;
  final KindEnum kind;

  /// Width / height of the photo; null without one.
  final double? aspectRatio;

  /// Decides which way it leans, so a photo always lies the same way.
  final int seed;
  final double border;

  static const _angles = [-0.02, 0.015, -0.012, 0.02];

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: _angles[seed % _angles.length],
    child: AspectRatio(
      aspectRatio: printRatio(aspectRatio),
      child: ItemThumb(photoUrl: photoUrl, kind: kind, iconSize: 40, border: border),
    ),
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
      borderRadius: BorderRadius.circular(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PhotoPrint(
            photoUrl: item.coverPhoto,
            kind: item.kind,
            aspectRatio: item.coverAspectRatio?.toDouble(),
            seed: item.id.hashCode,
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
            stockSummary(item),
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

/// Handwritten heading above a group, with an optional action on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {this.action, super.key});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 32, bottom: 6),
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
          const Snail(width: 72),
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
        title: "Couldn't load this",
        body: describeApiError(error),
        action: OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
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
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from library'),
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
