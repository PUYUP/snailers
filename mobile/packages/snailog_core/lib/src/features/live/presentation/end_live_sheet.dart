import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show VisibilityEnum;

import '../../../i18n/tr.dart';
import '../../collection/presentation/paper_fields.dart' show VisibilityPicker;

/// "Finish the session?" Who sees what was made is chosen once more: it starts as it was while
/// it was made, and nothing is published that wasn't asked for.
class EndLiveSheet extends StatefulWidget {
  const EndLiveSheet({required this.visibility, super.key});

  /// Who could watch.
  final VisibilityEnum visibility;

  @override
  State<EndLiveSheet> createState() => _EndLiveSheetState();
}

class _EndLiveSheetState extends State<EndLiveSheet> {
  late VisibilityEnum _visibility = widget.visibility;

  /// A draft is as it was: who sees it is for when it's done.
  void _close({required bool publish}) => Navigator.pop(context, (
    publish: publish,
    visibility: publish ? _visibility : widget.visibility,
  ));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Finish the session?'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(tr('Every photo and note stays with it. The last photo becomes its cover.')),
            const SizedBox(height: 24),
            Text(
              tr('Who can see it'),
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            VisibilityPicker(
              value: _visibility,
              onChanged: (value) => setState(() => _visibility = value),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => _close(publish: true),
              child: Text(switch (_visibility) {
                VisibilityEnum.private => tr('Finish, just for me'),
                VisibilityEnum.public => tr('Finish & publish'),
                _ => tr('Finish'),
              }, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _close(publish: false),
              child: Text(tr('Not done yet: keep it as a draft'), textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}
