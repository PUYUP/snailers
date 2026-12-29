import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../feed/application/feed_providers.dart';
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../../../ui/limits.dart';
import '../../../ui/responsive.dart';
import '../../../i18n/tr.dart';

/// What others see of me: avatar, name, @handle, bio.
class ProfileEditPage extends ConsumerWidget {
  const ProfileEditPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Profile'))),
      body: AsyncSection(
        value: profile,
        onRetry: () => ref.invalidate(myProfileProvider),
        builder: (profile) => _ProfileForm(profile: profile),
      ),
    );
  }
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({required this.profile});

  final Profile profile;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.name);
  late final _handle = TextEditingController(text: widget.profile.handle ?? '');
  late final _bio = TextEditingController(text: widget.profile.bio);
  bool _busy = false;
  bool _uploading = false;

  @override
  void dispose() {
    for (final c in [_name, _handle, _bio]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final file = await photoFrom(context, ImageSource.gallery, most: 1200);
    if (file == null || !mounted) return;
    setState(() => _uploading = true);
    await runAction(context, () => ref.read(feedActionsProvider).setAvatar(file));
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final handle = _handle.text.trim().replaceFirst('@', '');
    final ok = await runAction(
      context,
      () => ref
          .read(feedActionsProvider)
          .updateProfile(
            PatchedProfileRequest(
              name: _name.text.trim(),
              bio: _bio.text.trim(),
              handle: handle.isEmpty || handle == widget.profile.handle ? null : handle,
            ),
          ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Form(
      key: _formKey,
      child: ListView(
        padding: readable(context, const EdgeInsets.fromLTRB(24, 8, 24, 48)),
        children: [
          Center(
            child: GestureDetector(
              onTap: _uploading ? null : _pickAvatar,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AuthorAvatar(name: widget.profile.name, url: widget.profile.avatar, size: 96),
                  if (_uploading)
                    const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    ),
                ],
              ),
            ),
          ),
          Center(
            child: TextButton(
              onPressed: _uploading ? null : _pickAvatar,
              child: Text(tr('Change photo')),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _name,
            decoration: InputDecoration(labelText: tr('Name')),
            textCapitalization: TextCapitalization.words,
            inputFormatters: atMost(Limits.person),
          ),
          const SizedBox(height: 20),
          TextFormField(
            key: const Key('handle'),
            controller: _handle,
            decoration: InputDecoration(labelText: tr('Handle'), prefixText: '@'),
            autocorrect: false,
            // And the @ some write along with it.
            inputFormatters: atMost(Limits.handle + 1),
            validator: (v) {
              final text = (v ?? '').trim().replaceFirst('@', '').toLowerCase();
              if (text.isEmpty) return null;
              return RegExp(r'^[a-z0-9](?:[a-z0-9_.]{1,28}[a-z0-9])$').hasMatch(text)
                  ? null
                  : tr('3–30 letters, digits, _ or .');
            },
          ),
          const SizedBox(height: 6),
          Text(tr('How others find and mention you.'), style: muted),
          const SizedBox(height: 20),
          TextFormField(
            controller: _bio,
            decoration: InputDecoration(labelText: tr('Bio')),
            maxLength: Limits.bio,
            maxLines: null,
          ),
          const SizedBox(height: 6),
          Text(tr('Your email is never shown to anyone.'), style: muted),
          const SizedBox(height: 32),
          PrimaryButton(label: tr('Save'), busy: _busy, onPressed: _save),
        ],
      ),
    );
  }
}
