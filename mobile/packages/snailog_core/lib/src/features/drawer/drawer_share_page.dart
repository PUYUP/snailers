import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../theme/app_theme.dart';
import '../../ui/list_end.dart' show nearEnd;
import '../../ui/washi.dart' show paperShadow;
import '../collection/presentation/collection_widgets.dart' show ItemThumb, QuietMessage;
import '../collection/presentation/item_steps.dart' show itemBar;
import '../modules/hobbies.dart';
import '../share/share_look.dart';
import '../share/share_studio.dart';
import 'drawer_providers.dart';
import '../../i18n/tr.dart';

/// My drawer as a picture to share: the favorites first, up to nine things with a photo.
class DrawerSharePage extends ConsumerStatefulWidget {
  const DrawerSharePage({required this.author, super.key});

  final AuthorProfile author;

  static Future<void> open(BuildContext context, AuthorProfile author) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => DrawerSharePage(author: author)));

  @override
  ConsumerState<DrawerSharePage> createState() => _DrawerSharePageState();
}

class _DrawerSharePageState extends ConsumerState<DrawerSharePage> {
  int _paper = 0;
  ShareShape _shape = ShareShape.story;

  @override
  Widget build(BuildContext context) {
    final handle = widget.author.handle!;
    final provider = drawerProvider((handle: handle, tag: null));
    final loaded = ref.watch(provider);
    final items = {
      for (final item in [...widget.author.favorites, ...?loaded.value?.items])
        if (item.thumbnail != null && !item.sensitive) item.id: item,
    }.values.take(_shape == ShareShape.story ? 9 : 6).toList();
    // Those with a photo may be further down.
    final page = loaded.value;
    if (page != null && items.length < 6) {
      nearEnd(page, page.items.length, () => ref.read(provider.notifier).loadMore());
    }
    if (items.isEmpty) {
      return Scaffold(
        appBar: itemBar(context, title: tr('Share')),
        body: loaded.isLoading || (page != null && page.hasMore && !page.failed)
            ? const Center(child: CircularProgressIndicator())
            : QuietMessage(
                title: tr('No photos to share yet'),
                body: tr('Add a photo to something in your drawer first.'),
              ),
      );
    }
    return ShareStudio(
      photos: [for (final item in items) item.thumbnail!],
      sample: ItemThumb(photoUrl: items.first.thumbnail, kind: items.first.kind, radius: 0),
      picture: _Picture(
        look: ref.watch(shareLookProvider),
        shape: _shape,
        paper: sharePapers[_paper],
        items: items,
        signature:
            widget.author.webUrl?.replaceFirst(RegExp('^https?://'), '') ??
            '${ref.watch(hobbyProvider).appName} · @$handle',
      ),
      options: [
        PaperAndShape(
          paper: _paper,
          shape: _shape,
          onPaper: (paper) => setState(() => _paper = paper),
          onShape: (shape) => setState(() => _shape = shape),
        ),
      ],
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({
    required this.look,
    required this.shape,
    required this.paper,
    required this.items,
    required this.signature,
  });

  final ShareLook look;
  final ShareShape shape;
  final SharePaper paper;
  final List<DrawerItem> items;
  final String signature;

  static const _leans = [-0.09, 0.06, 0.1, 0.07, -0.06, -0.08, -0.07, 0.08, 0.05];

  @override
  Widget build(BuildContext context) {
    final tall = shape == ShareShape.story;
    final vintage = look == ShareLook.vintage;
    final title = Text(
      tr('What’s in my drawer'),
      textAlign: TextAlign.center,
      style: AppTheme.handwritten(
        fontSize: tall ? 44 : 38,
        height: 1.05,
        color: vintage ? AppTheme.ink : LookBackdrop.inkOf(look),
      ),
    );
    final page = Column(
      children: [
        SizedBox(height: tall ? 18 : 4),
        title,
        SizedBox(height: tall ? 18 : 8),
        Expanded(child: LayoutBuilder(builder: (context, box) => _spread(box.biggest))),
      ],
    );
    return LookBackdrop(
      look: look,
      size: shape.size,
      paper: paper,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, tall ? 28 : 16, 20, 16),
        child: Column(
          children: [
            Expanded(
              child: vintage
                  ? AgedSheet(padding: const EdgeInsets.fromLTRB(10, 8, 10, 10), child: page)
                  : page,
            ),
            const SizedBox(height: 12),
            LookSignature(signature, ink: LookBackdrop.inkOf(look)),
          ],
        ),
      ),
    );
  }

  /// Rows as even as they get, each print as large as they all fit.
  Widget _spread(Size room) {
    final columns = switch (items.length) {
      1 => 1,
      < 5 => 2,
      _ => 3,
    };
    final rows = (items.length / columns).ceil();
    const gap = 14.0;
    final width = math.min(
      (room.width - gap * (columns + 1)) / columns,
      ((room.height - gap * (rows + 1)) / rows) / 1.14,
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (var row = 0; row < rows; row++)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (var i = row * columns; i < math.min(items.length, (row + 1) * columns); i++)
                Transform.rotate(angle: _leans[i % 9], child: _print(items[i], width)),
            ],
          ),
      ],
    );
  }

  Widget _print(DrawerItem item, double width) {
    final photo = ItemThumb(
      photoUrl: item.thumbnail,
      kind: item.kind,
      radius: look == ShareLook.washi ? 9 : 2,
    );
    return Container(
      width: width,
      height: width * 1.14,
      padding: look == ShareLook.polaroid
          ? EdgeInsets.fromLTRB(5, 5, 5, width * 0.2)
          : const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: AppTheme.print,
        borderRadius: BorderRadius.circular(look == ShareLook.washi ? 13 : 4),
        border: look == ShareLook.night
            ? Border.all(color: const Color(0xFFE9BC58), width: 2)
            : null,
        boxShadow: paperShadow,
      ),
      child: SizedBox.expand(child: photo),
    );
  }
}
