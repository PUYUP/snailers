import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../auth/application/auth_controller.dart';

/// The signed-in user, from the generated client (`GET /api/v1/users/me/`).
final meProvider = FutureProvider.autoDispose<User>(
  (ref) => ref.watch(snailstampApiProvider).users.usersMeRetrieve(),
);

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('snailstamp'),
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
          ],
        ),
      ),
    );
  }
}
