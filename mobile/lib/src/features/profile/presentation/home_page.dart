import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../../core/network/api_errors.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../../routing/router.dart';
import '../../collection/presentation/collection_widgets.dart';

/// The signed-in user, from the generated client (`GET /api/v1/users/me/`).
final meProvider = FutureProvider.autoDispose<User>(
  (ref) => ref.watch(snailogApiProvider).users.usersMeRetrieve(),
);

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: ref.read(authControllerProvider.notifier).signOut,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(meProvider.future),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            switch (me) {
              AsyncData(:final value) => ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text(value.name.isEmpty ? value.email : value.name),
                subtitle: Text(
                  'Member since ${MaterialLocalizations.of(context).formatMediumDate(value.dateJoined.toLocal())}',
                ),
              ),
              AsyncError(:final error) => Text(
                error is DioException
                    ? describeNetworkError(error)
                    : 'Could not load your profile.',
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
            const SectionHeader('Home'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.apps_rounded),
              title: const Text('Hobbies on home'),
              subtitle: const Text('Choose which hobbies show on the home screen'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Routes.hobbies),
            ),
            const SectionHeader('Account'),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                onPressed: () => _deleteAccount(context, ref),
                child: const Text('Delete account'),
              ),
            ),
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
  if (deleted == true) await ref.read(authControllerProvider.notifier).signOut();
}

/// Asks for the password, then erases the account and everything in it.
class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || _password.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(snailogApiProvider)
          .users
          .usersMeDeleteCreate(body: DeleteAccountRequest(password: _password.text));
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
      title: const Text('Delete your account?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Your whole collection, its history and photos are erased for good. '
            'This can’t be undone.',
          ),
          const SizedBox(height: 16),
          PasswordField(
            key: const Key('delete-password'),
            controller: _password,
            label: 'Password',
            onFieldSubmitted: (_) => _delete(),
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
          child: const Text('Cancel'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: error),
          onPressed: _busy ? null : _delete,
          child: Text(_busy ? 'Deleting…' : 'Delete'),
        ),
      ],
    );
  }
}
