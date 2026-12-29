import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Something to say later on, to whoever is looking at [context] now: at the bottom of the
/// page, or over the sheet or dialog that's open. A snack bar would be behind that.
void Function(String text) voiceOf(BuildContext context) {
  final messenger = ScaffoldMessenger.of(context);
  void below(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  final route = ModalRoute.of(context);
  if (route is! PopupRoute) return below;
  final overlay = Overlay.of(context, rootOverlay: true);
  return (text) {
    if (!route.isActive || !overlay.mounted) return below(text);
    sayOver(overlay, text);
  };
}

/// Says [text] right away.
void say(BuildContext context, String text) => voiceOf(context)(text);

/// Over whatever is open there: for what comes by itself.
void sayOver(OverlayState overlay, String text) {
  late final OverlayEntry note;
  note = OverlayEntry(
    builder: (_) => _Note(text: text, onGone: () => note.remove()),
  );
  overlay.insert(note);
}

/// Dressed as a snack bar, at the top: neither the sheet nor the keyboard covers it there.
class _Note extends StatefulWidget {
  const _Note({required this.text, required this.onGone});

  final String text;
  final VoidCallback onGone;

  @override
  State<_Note> createState() => _NoteState();
}

class _NoteState extends State<_Note> with SingleTickerProviderStateMixin {
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  late final Timer _stays;

  @override
  void initState() {
    super.initState();
    unawaited(_in.forward());
    _stays = Timer(const Duration(seconds: 5), _go);
  }

  bool _going = false;

  Future<void> _go() async {
    if (_going) return;
    _going = true;
    await _in.reverse().orCancel.catchError((Object _) {});
    if (mounted) widget.onGone();
  }

  @override
  void dispose() {
    _stays.cancel();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final look = theme.snackBarTheme;
    final slide = CurvedAnimation(parent: _in, curve: Curves.easeOutCubic);
    return Positioned(
      left: 16,
      right: 16,
      top: MediaQuery.paddingOf(context).top + 12,
      child: FadeTransition(
        opacity: slide,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -0.4), end: Offset.zero).animate(slide),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Semantics(
                liveRegion: true,
                child: Material(
                  color: look.backgroundColor ?? theme.colorScheme.inverseSurface,
                  elevation: 4,
                  shape:
                      look.shape ?? RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => unawaited(_go()),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                      child: Text(
                        widget.text,
                        style:
                            look.contentTextStyle ??
                            theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onInverseSurface,
                            ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
