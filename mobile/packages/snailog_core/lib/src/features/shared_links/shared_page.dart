import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../collection/presentation/collection_widgets.dart';
import '../drawer/drawer_item_page.dart';
import '../feed/application/feed_providers.dart' show feedApiProvider;
import '../live/presentation/creation_page.dart';
import '../../i18n/tr.dart';

enum _Kind { creation, gear, gone }

/// A link doesn't say what it is about; the server does.
final _kindProvider = FutureProvider.autoDispose.family<_Kind, String>((ref, id) async {
  final api = ref.watch(feedApiProvider);
  Future<bool> has(Future<Object?> item) async {
    try {
      await item;
      return true;
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return false;
      rethrow;
    }
  }

  if (await has(api.feedRetrieve(id: id))) return _Kind.creation;
  return await has(api.feedDrawerRetrieve(id: id)) ? _Kind.gear : _Kind.gone;
});

/// What someone shared a link to.
class SharedPage extends ConsumerWidget {
  const SharedPage({required this.itemId, super.key});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(_kindProvider(itemId));
    return switch (kind.value) {
      _Kind.creation => CreationPage(creationId: itemId),
      _Kind.gear => DrawerItemPage(itemId: itemId),
      _ => Scaffold(
        appBar: AppBar(),
        body: AsyncSection(
          value: kind,
          onRetry: () => ref.invalidate(_kindProvider(itemId)),
          builder: (_) => Center(
            child: QuietMessage(
              title: tr('Not here anymore'),
              body: tr('It was made private or removed, or you hid it.'),
            ),
          ),
        ),
      ),
    };
  }
}
