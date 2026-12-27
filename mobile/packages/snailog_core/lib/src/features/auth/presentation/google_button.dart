import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/auth_controller.dart';
import 'auth_ui.dart';
import 'google_g.dart';
import '../../../i18n/tr.dart';

/// "Continue with Google" over the email form, for signing in and up alike. Takes no room
/// where it can't be used.
class ContinueWithGoogle extends ConsumerStatefulWidget {
  const ContinueWithGoogle({super.key});

  @override
  ConsumerState<ContinueWithGoogle> createState() => _ContinueWithGoogleState();
}

class _ContinueWithGoogleState extends ConsumerState<ContinueWithGoogle> {
  bool _busy = false;
  String? _error;

  Future<void> _continue() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref.read(authControllerProvider.notifier).continueWithGoogle();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(googleAccountsProvider).canSignIn) return const SizedBox.shrink();
    final theme = Theme.of(context);
    // Google's own colours for its button, light and dark.
    final (fill, line, ink) = theme.brightness == Brightness.dark
        ? (const Color(0xFF131314), const Color(0xFF8E918F), const Color(0xFFE3E3E3))
        : (Colors.white, const Color(0xFF747775), const Color(0xFF1F1F1F));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          key: const Key('google'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: fill,
            foregroundColor: ink,
            side: BorderSide(color: line),
          ),
          onPressed: _busy ? null : _continue,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_busy)
                SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 1.6, color: line),
                )
              else
                const GoogleG(),
              const SizedBox(width: 12),
              Flexible(
                child: Text(tr('Continue with Google'), style: TextStyle(color: ink)),
              ),
            ],
          ),
        ),
        if (_error case final error?) FormMessage(error),
        const SizedBox(height: 24),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                tr('or'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
