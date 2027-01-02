import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../ui/limits.dart';
import '../../../ui/packs/pack.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../collection/presentation/labels.dart';
import '../../collection/presentation/paper_fields.dart' show VisibilityPicker;
import '../../packs/pack_choice.dart';
import '../../packs/pack_picker.dart';
import '../../people/guests.dart';
import '../../people/sight.dart';
import '../application/live_providers.dart';
import '../../../i18n/tr.dart';

/// Who sees a session, whether it's sensitive, and the washi it wears: when starting one,
/// and while it goes on.
class LiveLook extends StatelessWidget {
  const LiveLook({
    required this.visibility,
    required this.people,
    required this.sensitive,
    required this.pack,
    required this.onVisibility,
    required this.onSensitive,
    required this.onPack,
    this.url,
    super.key,
  });

  final VisibilityEnum visibility;

  /// Who the chosen people are.
  final ChosenPeople people;

  /// Its link, for a session that goes on.
  final String? url;
  final bool sensitive;
  final WashiPack pack;
  final ValueChanged<VisibilityEnum> onVisibility;
  final ValueChanged<bool> onSensitive;
  final ValueChanged<WashiPack> onPack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VisibilityPicker(
          value: visibility,
          onChanged: onVisibility,
          people: people,
          action: switch (url) {
            final url? => CopyLink(url),
            _ => null,
          },
          explain: (visibility) => switch (visibility) {
            VisibilityEnum.public => tr('Everyone can watch. Your followers are told.'),
            VisibilityEnum.unlisted => tr('Only people with the link can follow along.'),
            VisibilityEnum.private => tr('Only you. Nobody can follow along.'),
            _ => visibility.explanation,
          },
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          value: sensitive,
          onChanged: onSensitive,
          title: Text(tr('Sensitive content')),
          subtitle: Text(tr('Photos are blurred until someone taps to view.'), style: muted),
        ),
        const SizedBox(height: 12),
        PackPicker(title: tr('Dress it up'), value: pack, onChanged: onPack),
      ],
    );
  }
}

/// The same choices again, for a session that goes on.
class LiveSettingsSheet extends ConsumerStatefulWidget {
  const LiveSettingsSheet({required this.session, super.key});

  final LiveSessionDetail session;

  static Future<void> open(BuildContext context, LiveSessionDetail session) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => LiveSettingsSheet(session: session),
      );

  @override
  ConsumerState<LiveSettingsSheet> createState() => _LiveSettingsSheetState();
}

class _LiveSettingsSheetState extends ConsumerState<LiveSettingsSheet> {
  late final WashiPack _had = WashiPack.of(widget.session.pack);
  late final _name = TextEditingController(text: widget.session.name);
  late VisibilityEnum _visibility = widget.session.visibility;
  late bool _sensitive = widget.session.sensitive;
  late WashiPack _pack = _had;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    if (!canWear(ref, _pack, had: _had)) {
      if (!await offerPack(context, ref, _pack) || !mounted) return;
    }
    final sure = await sureOfSight(
      context,
      before: widget.session.visibility,
      now: _visibility,
      live: true,
    );
    if (!sure || !mounted) return;
    setState(() => _busy = true);
    final saved = await runAction(
      context,
      () => ref
          .read(liveActionsProvider)
          .change(
            widget.session.id,
            PatchedChangeRequest(
              name: name,
              visibility: _visibility,
              sensitive: _sensitive,
              // One this version doesn't know stays.
              pack: _pack == _had ? null : _pack.id,
            ),
          ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('Live settings'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 20),
          TextField(
            key: const Key('live-name'),
            controller: _name,
            decoration: InputDecoration(labelText: tr('What are you making?')),
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: atMost(Limits.name),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 24),
          LiveLook(
            visibility: _visibility,
            people: ChosenPeople.of(
              widget.session.creationId,
              session: widget.session.id,
              name: widget.session.name,
              url: widget.session.shareUrl,
            ),
            // The link is there for what's saved, not for what's only been picked.
            url: _visibility == widget.session.visibility ? widget.session.shareUrl : null,
            sensitive: _sensitive,
            pack: _pack,
            onVisibility: (value) => setState(() => _visibility = value),
            onSensitive: (value) => setState(() => _sensitive = value),
            onPack: (pack) => setState(() => _pack = pack),
          ),
          const SizedBox(height: 20),
          PrimaryButton(
            label: _pack == _had || ref.watch(packOpenProvider)(_pack)
                ? tr('Save')
                : tr('Use {label} with PRO', {'label': _pack.label}),
            busy: _busy,
            onPressed: _name.text.trim().isEmpty ? null : _save,
          ),
        ],
      ),
    ),
  );
}
