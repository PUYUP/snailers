import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../../core/network/api_errors.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../canvas/shelf.dart' show Shelf;
import '../../collection/presentation/collection_widgets.dart' show AsyncSection, runAction;
import '../../comments/presentation/who_comments.dart';
import '../../feed/application/feed_providers.dart' show feedActionsProvider, myProfileProvider;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../../feed/presentation/share_page_sheet.dart';
import '../../kept/kept_bar.dart';
import '../../kept/kept_collection.dart';
import '../../kept/what_waits.dart';
import '../../live/application/live_outbox.dart';
import '../../pro/pro_entry.dart';
import '../../pro/pro_status.dart';
import '../../video/video_controls.dart' show videoIsThereProvider;
import '../../video/video_store.dart';
import '../../video/videos.dart';
import '../../sound/microphone.dart';
import '../../sound/sound_store.dart';
import '../../sound/sounds.dart';
import '../../../routing/router.dart';
import '../../../ui/brand.dart' show Shell;
import '../../../ui/bubble.dart';
import '../../../ui/legal.dart';
import '../../../ui/responsive.dart';
import 'appearance.dart';
import '../../../i18n/tr.dart';

/// The signed-in user, from the generated client (`GET /api/v1/users/me/`).
final meProvider = FutureProvider.autoDispose<User>(
  (ref) => ref.watch(snailogApiProvider).users.usersMeRetrieve(),
);

/// Your account: who you are to others, signing out, and deleting it all.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Account')),
        actions: [
          IconButton(
            tooltip: tr('Sign out'),
            icon: const Icon(Icons.logout),
            onPressed: () => unawaited(_signOut(context, ref)),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () {
          ref.invalidate(myProfileProvider);
          return runAction(context, () => ref.refresh(meProvider.future));
        },
        child: ListView(
          padding: readable(context, const EdgeInsets.all(24)),
          children: [
            const KeptBar(margin: EdgeInsets.only(bottom: 16)),
            AsyncSection(
              value: me,
              onRetry: () => ref
                ..invalidate(myProfileProvider)
                ..invalidate(meProvider),
              builder: (user) =>
                  _ProfileCard(user: user, profile: ref.watch(myProfileProvider).value),
            ),
            const ProEntry(),
            const SizedBox(height: 36),
            const Appearance(),
            const SizedBox(height: 28),
            OutlinedButton.icon(
              onPressed: () => context.push(Routes.notificationSettings),
              icon: const Icon(Icons.notifications_none_rounded, size: 22),
              label: Text(tr('Notification settings')),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => context.push(Routes.safety),
              icon: const Icon(Icons.shield_outlined, size: 22),
              label: Text(tr('Blocked and reported')),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: switch (ref.watch(myProfileProvider).value) {
                null => null,
                final profile => () => unawaited(_chooseWho(context, ref, profile)),
              },
              icon: const Bubble(size: 21),
              label: Text(tr('Who can comment')),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => context.push(Routes.export),
              icon: const Icon(Icons.folder_zip_outlined, size: 22),
              label: Text(tr('Download my data')),
            ),
            if (ref.watch(microphoneProvider).isThere) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => context.push(Routes.sounds),
                icon: const Shell(size: 22),
                label: Text(tr('Sound recordings')),
              ),
            ],
            if (ref.watch(videoIsThereProvider) ||
                (ref.watch(videosProvider).value ?? const []).isNotEmpty) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => context.push(Routes.videos),
                icon: const Icon(Icons.videocam_outlined, size: 22),
                label: Text(tr('Your videos')),
              ),
            ],
            if (ref.watch(keptProvider.notifier).isOn) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => context.push(Routes.kept),
                icon: const Icon(Icons.cloud_off_outlined, size: 22),
                label: Text(tr('Without internet')),
              ),
            ],
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton(onPressed: openTerms, child: Text(tr('Community rules'))),
                TextButton(onPressed: openPrivacy, child: Text(tr('Privacy'))),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  onPressed: () => _deleteAccount(context, ref),
                  child: Text(tr('Delete account')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What wasn't sent yet stays on this phone: whoever leaves it for another one should know.
Future<void> _signOut(BuildContext context, WidgetRef ref) async {
  final (:waiting, :refused, offline: _, isQuiet: _) = ref.read(whatWaitsProvider);
  final left = waiting + refused;
  final sure =
      left == 0 ||
      (await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(tr('Sign out?')),
              content: Text(
                tr(
                  'Changes that weren’t sent yet: {count}. They stay on this phone, and go on when you sign in here again.',
                  {'count': left},
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('Sign out')),
                ),
              ],
            ),
          ) ??
          false);
  if (sure) await ref.read(authControllerProvider.notifier).signOut();
}

/// On what they share from now on, and on what's shared already.
Future<void> _chooseWho(BuildContext context, WidgetRef ref, Profile profile) async {
  final who = await chooseWho(
    context,
    now: profile.whoComments,
    about: tr('On everything you share, unless you choose otherwise for one of them.'),
  );
  if (who == null || !context.mounted) return;
  final actions = ref.read(feedActionsProvider);
  await runAction(context, () => actions.updateProfile(PatchedProfileRequest(whoComments: who)));
}

/// How others see you, and the way to change it.
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.user, required this.profile});

  final User user;

  /// Null while it loads.
  final Profile? profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final name = user.name.isEmpty ? user.email : user.name;
    final joined = MaterialLocalizations.of(context).formatMonthYear(user.dateJoined.toLocal());
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AuthorAvatar(name: name, url: profile?.avatar, size: 64),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.titleLarge),
                      if (profile case final profile?)
                        Text(
                          profile.handle == null ? tr('No handle yet') : '@${profile.handle}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      Text(tr('On snailog since {joined}', {'joined': joined}), style: muted),
                    ],
                  ),
                ),
              ],
            ),
            if (profile case Profile(:final bio) when bio.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(bio, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: 20),
            OutlinedButton(
              onPressed: () => context.push(Routes.editProfile),
              child: Text(tr('Edit profile')),
            ),
            if (profile?.handle case final handle?) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => context.push(Routes.author(handle)),
                child: Text(tr('See my page')),
              ),
            ],
            if (profile != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => SharePageSheet.show(context),
                icon: const Icon(Icons.ios_share_rounded, size: 20),
                label: Text(tr('Share my profile')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
  final deleted = await showDialog<bool>(
    context: context,
    builder: (_) => const _DeleteAccountDialog(),
  );
  if (deleted != true) return;
  final auth = ref.read(authControllerProvider.notifier);
  // The journals on this phone go too. Where they are is only known while someone is signed in.
  final journals = await Shelf.place.then<String?>((place) => place, onError: (_) => null);
  await ref.read(keptProvider.notifier).signedOut(forGood: true);
  await ref.read(liveOutboxProvider.notifier).signedOut(forGood: true);
  final sounds = await ref
      .read(soundStoreProvider.future)
      .then<SoundStore?>((store) => store, onError: (_) => null);
  final videos = await ref
      .read(videoStoreProvider.future)
      .then<VideoStore?>((store) => store, onError: (_) => null);
  await auth.signOut();
  await videos?.erase().onError((error, _) => debugPrint('Videos not erased: $error'));
  await sounds?.erase().onError((error, _) => debugPrint('Sounds not erased: $error'));
  if (journals == null) return;
  await Shelf.erase(journals).onError((error, _) => debugPrint('Journals not erased: $error'));
}

/// Asks for the password, or the address of an account that has none (made with Google), then erases the account and everything in it.
class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  final _proof = TextEditingController();

  late final bool _hasPassword = ref.read(meProvider).value?.hasPassword ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _proof.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || _proof.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(snailogApiProvider)
          .users
          .usersMeDeleteCreate(
            body: _hasPassword
                ? DeleteAccountRequest(password: _proof.text)
                : DeleteAccountRequest(email: _proof.text),
          );
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = describeApiError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return AlertDialog(
      scrollable: true,
      title: Text(tr('Delete your account?')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'Your whole collection, its history and photos are erased for good. This can’t be undone.',
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: _busy
                  ? null
                  : () {
                      final router = GoRouter.of(context);
                      Navigator.pop(context, false);
                      unawaited(router.push(Routes.export));
                    },
              child: Text(tr('Download my data')),
            ),
          ),
          if (ref.watch(proProvider) case final pro? when pro.renews && pro.store.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              tr(
                'Your snailog PRO isn’t stopped by this: you pay for it until you stop it in {storeName}.',
                {'storeName': storeName(pro.store)},
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 16),
          if (_hasPassword)
            PasswordField(
              key: const Key('delete-password'),
              controller: _proof,
              label: tr('Password'),
              onFieldSubmitted: (_) => _delete(),
            )
          else
            TextField(
              key: const Key('delete-email'),
              controller: _proof,
              decoration: InputDecoration(labelText: tr('Type your email address')),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              onSubmitted: (_) => _delete(),
            ),
          if (_error case final message?) ...[
            const SizedBox(height: 12),
            Text(message, style: TextStyle(color: error)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text(tr('Cancel')),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: error),
          onPressed: _busy ? null : _delete,
          child: Text(_busy ? tr('Deleting…') : tr('Delete')),
        ),
      ],
    );
  }
}
