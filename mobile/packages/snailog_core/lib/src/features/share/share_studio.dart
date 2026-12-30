import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../theme/app_theme.dart';
import '../../routing/router.dart';
import '../../theme/palette.dart';
import '../../ui/net_picture.dart';
import '../../ui/snail.dart';
import '../../ui/studio.dart';
import '../../ui/washi.dart';
import '../pro/pro_badge.dart';
import '../pro/pro_status.dart';
import '../collection/presentation/item_steps.dart' show itemBar;
import 'share_look.dart';
import '../../ui/packs/pack.dart';
import '../../i18n/tr.dart';

typedef SharePicture = Future<void> Function(Uint8List png, Rect? from);

/// Hands a picture to the phone's own share sheet: Instagram, WhatsApp, or saving it. A
/// browser that can't share downloads it.
final sharePictureProvider = Provider<SharePicture>(
  (_) =>
      (png, from) => SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png', name: 'snailog.png')],
          fileNameOverrides: const ['snailog.png'],
          sharePositionOrigin: from,
        ),
      ),
);

/// A photo in a picture to share, as sharp as that picture is (1080 across).
ImageProvider sharedPhoto(BuildContext context, String url) =>
    netPicture(context, url, atLeast: 1440);

/// The picture to share, as it will be, and below it the looks to choose from and whatever
/// else can be chosen for this one.
class ShareStudio extends ConsumerStatefulWidget {
  const ShareStudio({
    required this.picture,
    required this.sample,
    this.options = const [],
    this.photos = const [],
    this.photo,
    this.roomy = 640,
    super.key,
  });

  /// In the look that's chosen (`shareLookProvider`).
  final Widget picture;

  /// What the small examples of the looks have in their frame.
  final Widget sample;
  final List<Widget> options;

  /// The photos in the picture: it's not made before they're all there.
  final List<String> photos;

  /// The one it's all about ([sharedPhoto]): without it there's nothing to share.
  final String? photo;

  /// How high a screen has to be to show it all at once.
  final double roomy;

  @override
  ConsumerState<ShareStudio> createState() => _ShareStudioState();
}

class _ShareStudioState extends ConsumerState<ShareStudio> {
  final _picture = GlobalKey();
  final _button = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      Object? missing;
      await Future.wait([
        for (final url in widget.photos)
          precacheImage(netPicture(context, url), context, onError: (_, _) {}),
        if (widget.photo case final url?)
          precacheImage(sharedPhoto(context, url), context, onError: (error, _) => missing = error),
      ]);
      // Rather nothing than a frame with nothing in it.
      if (missing case final error?) throw error;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary = _picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final box = _button.currentContext?.findRenderObject() as RenderBox?;
      await ref.read(sharePictureProvider)(
        data!.buffer.asUint8List(),
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object catch (error, trace) {
      debugPrint('Sharing failed: $error\n$trace');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('Couldn\'t share the picture. Try again.'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(shareLookProvider).pro && !ref.watch(hasEverythingProvider);
    return Scaffold(
      appBar: itemBar(context, title: tr('Share')),
      body: StudioLayout(
        roomy: widget.roomy,
        preview: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Center(
            child: FittedBox(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: DecoratedBox(
                  decoration: const BoxDecoration(boxShadow: paperShadow),
                  child: RepaintBoundary(
                    key: _picture,
                    child: ClipRect(child: widget.picture),
                  ),
                ),
              ),
            ),
          ),
        ),
        tools: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ShareLooks(sample: widget.sample),
              for (final option in widget.options) ...[const SizedBox(height: 10), option],
              const SizedBox(height: 14),
              if (locked) ...[
                FilledButton(
                  onPressed: () => context.push(Routes.pro),
                  child: Text(tr('Share it with PRO')),
                ),
                TextButton(
                  onPressed: () => ref.read(shareLookProvider.notifier).choose(ShareLook.washi),
                  child: Text(tr('Use Washi instead')),
                ),
              ] else
                FilledButton.icon(
                  key: _button,
                  onPressed: _busy ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text(_busy ? tr('Making the picture…') : tr('Share')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small example of each look.
class ShareLooks extends ConsumerWidget {
  const ShareLooks({required this.sample, super.key});

  final Widget sample;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(shareLookProvider);
    final everything = ref.watch(hasEverythingProvider);
    final theme = Theme.of(context);
    void choose(ShareLook look) => ref.read(shareLookProvider.notifier).choose(look);
    return Row(
      spacing: 6,
      children: [
        for (final look in ShareLook.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: look == chosen,
              label: look.label,
              excludeSemantics: true,
              onTap: () => choose(look),
              child: InkWell(
                key: Key('look-${look.name}'),
                onTap: () => choose(look),
                borderRadius: BorderRadius.circular(18),
                child: Column(
                  children: [
                    ProTagged(
                      tagged: look.pro && !everything,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 74,
                        height: 90,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(17),
                          border: Border.all(
                            color: look == chosen
                                ? theme.colorScheme.onSurface
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: LookBackdrop(
                              look: look,
                              size: const Size(250, 310),
                              paper: sharePapers[look == ShareLook.polaroid ? 2 : 0],
                              child: Center(
                                child: FramedPhoto(
                                  look: look,
                                  size: const Size(150, 180),
                                  tape: sharePapers.first.$2,
                                  ages: sample is! SnailSample,
                                  child: sample,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      look.label,
                      maxLines: 1,
                      softWrap: false,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 14,
                        fontWeight: look == chosen ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// What's in the frame of the examples when there's no photo to show.
class SnailSample extends StatelessWidget {
  const SnailSample({super.key});

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.light(),
    child: const ColoredBox(
      color: AppTheme.sage,
      child: Center(child: Snail(width: 96)),
    ),
  );
}

/// The papers to choose from.
class SharePapers extends StatelessWidget {
  const SharePapers({required this.paper, required this.onPaper, this.pack, super.key});

  /// Its paper comes before the others.
  final WashiPack? pack;

  /// Which of them, [pack]'s and [sharePapers].
  final int paper;
  final ValueChanged<int> onPaper;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, color) in [
          ?pack?.paper,
          for (final (paper, _) in sharePapers) paper.of(context),
        ].indexed)
          Semantics(
            button: true,
            selected: index == paper,
            label: tr('Paper {x}', {'x': index + 1}),
            child: InkResponse(
              onTap: () => onPaper(index),
              radius: 24,
              child: Container(
                width: 30,
                height: 30,
                margin: const EdgeInsets.only(right: 6, top: 4, bottom: 4),
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: index == paper ? colors.onSurface : colors.outline,
                    width: index == paper ? 2.5 : 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Its paper, for a look that has a choice of them, and its shape.
class PaperAndShape extends ConsumerWidget {
  const PaperAndShape({
    required this.paper,
    required this.shape,
    required this.onPaper,
    required this.onShape,
    this.pack,
    super.key,
  });

  /// Its paper comes before the others.
  final WashiPack? pack;

  /// Which of them, [pack]'s and [sharePapers].
  final int paper;
  final ShareShape shape;
  final ValueChanged<int> onPaper;
  final ValueChanged<ShareShape> onShape;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        if (ref.watch(shareLookProvider).onPaper)
          SharePapers(pack: pack, paper: paper, onPaper: onPaper)
        else
          // The shapes stay where they are.
          const SizedBox.shrink(),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final one in ShareShape.values)
              Padding(
                padding: EdgeInsets.only(left: one == ShareShape.values.first ? 0 : 6),
                child: ChoiceChip(
                  label: Text(one.label),
                  showCheckmark: false,
                  selected: one == shape,
                  onSelected: (_) => onShape(one),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
