import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../application/feed_providers.dart';

typedef ShareLink = Future<void> Function(String url, Rect? from);

/// Hands a link to the phone's own share sheet.
final shareLinkProvider = Provider<ShareLink>(
  (_) =>
      (url, from) =>
          SharePlus.instance.share(ShareParams(uri: Uri.parse(url), sharePositionOrigin: from)),
);

/// The link to a maker's page on the web, for a bio or a message. Someone else's: straight
/// to the phone's share sheet ([url]). Mine: see [SharePageSheet].
class SharePageButton extends ConsumerWidget {
  const SharePageButton({this.url, super.key});

  final String? url;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: url == null ? 'Share my profile' : 'Share this profile',
    icon: const Icon(Icons.ios_share_rounded, size: 22),
    onPressed: () => switch (url) {
      final url? => runAction(context, () => ref.read(shareLinkProvider)(url, _place(context))),
      null => SharePageSheet.show(context),
    },
  );
}

/// Copies the link to my page; while the page is off, offers to turn it on.
class CopyPageLinkButton extends StatelessWidget {
  const CopyPageLinkButton({required this.profile, super.key});

  final Profile profile;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Copy link to my profile',
    icon: const Icon(Icons.link_rounded, size: 24),
    onPressed: () async {
      final url = profile.webUrl;
      if (url == null || !profile.webPage) return SharePageSheet.show(context);
      await Clipboard.setData(ClipboardData(text: url));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
    },
  );
}

/// Where the share sheet comes from on a tablet.
Rect? _place(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
}

/// My page on the web: off until I turn it on, then its link to share or copy.
class SharePageSheet extends ConsumerStatefulWidget {
  const SharePageSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const SharePageSheet(),
  );

  @override
  ConsumerState<SharePageSheet> createState() => _SharePageSheetState();
}

class _SharePageSheetState extends ConsumerState<SharePageSheet> {
  bool _busy = false;
  bool _copied = false;

  Future<void> _turn({required bool on}) async {
    if (_busy) return;
    setState(() => _busy = true);
    await runAction(context, () async {
      await ref.read(feedActionsProvider).updateProfile(PatchedProfileRequest(webPage: on));
      await ref.read(myProfileProvider.future);
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    // A snack bar would be under this sheet.
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = ref.watch(myProfileProvider);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Share my profile', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            AsyncSection(
              value: profile,
              onRetry: () => ref.invalidate(myProfileProvider),
              builder: (profile) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _body(theme, profile),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(ThemeData theme, Profile profile) {
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final url = profile.webUrl;
    if (url == null) {
      return [
        Text('Pick a @handle first: it’s part of the link.', style: quiet),
        const SizedBox(height: 20),
        PrimaryButton(
          label: 'Pick a handle',
          busy: false,
          onPressed: () {
            final router = GoRouter.of(context);
            Navigator.pop(context);
            router.push(Routes.editProfile);
          },
        ),
      ];
    }
    final address = Text(
      url.replaceFirst(RegExp('^https?://'), ''),
      textAlign: TextAlign.center,
      style: theme.textTheme.titleMedium,
    );
    if (!profile.webPage) {
      return [
        Text(
          'One link for your bio. Anyone who has it sees your public creations and your '
          'drawer, also without snailog. What’s private stays private.',
          style: quiet,
        ),
        const SizedBox(height: 20),
        address,
        const SizedBox(height: 20),
        PrimaryButton(label: 'Turn on', busy: _busy, onPressed: () => _turn(on: true)),
      ];
    }
    return [
      Text('Anyone with this link sees your public creations and your drawer.', style: quiet),
      const SizedBox(height: 20),
      address,
      const SizedBox(height: 20),
      Builder(
        builder: (context) => PrimaryButton(
          label: 'Share link',
          busy: false,
          onPressed: () =>
              runAction(context, () => ref.read(shareLinkProvider)(url, _place(context))),
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton(onPressed: () => _copy(url), child: Text(_copied ? 'Copied' : 'Copy link')),
      const SizedBox(height: 6),
      TextButton(
        onPressed: _busy ? null : () => _turn(on: false),
        child: const Text('Turn off this page'),
      ),
    ];
  }
}
