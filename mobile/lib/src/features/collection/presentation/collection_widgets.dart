import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData, AsyncError, AsyncValue;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import 'labels.dart';

/// Photo (or a quiet placeholder with the kind's icon), with paper-like corners.
class ItemThumb extends StatelessWidget {
  const ItemThumb({required this.photoUrl, required this.kind, this.iconSize = 28, super.key});

  final String? photoUrl;
  final KindEnum kind;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Center(
        child: Icon(kind.icon, size: iconSize, color: colors.onSurfaceVariant),
      ),
    );
    final url = photoUrl;
    if (url == null) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
        frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : placeholder,
      ),
    );
  }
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ItemThumb(photoUrl: item.coverPhoto, kind: item.kind),
          ),
          const SizedBox(height: 10),
          Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 2),
          Text(
            stockSummary(item),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Small letter-spaced heading above a group, with an optional action on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {this.action, super.key});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 40, bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(title.toUpperCase(), style: Theme.of(context).textTheme.labelSmall)),
          ?action,
        ],
      ),
    );
  }
}

/// A quiet, centered message for empty lists and errors.
class QuietMessage extends StatelessWidget {
  const QuietMessage({required this.title, this.body, this.action, this.icon, super.key});

  final String title;
  final String? body;
  final Widget? action;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 32, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 20),
          ],
          Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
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
