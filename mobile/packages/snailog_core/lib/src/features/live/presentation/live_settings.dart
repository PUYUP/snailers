import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../ui/limits.dart';
import '../../../ui/packs/pack.dart';
import '../../../ui/surely.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../collection/presentation/labels.dart';
import '../../packs/pack_choice.dart';
import '../../packs/pack_picker.dart';
import '../application/live_providers.dart';
import '../../../i18n/tr.dart';

/// Who sees a session, whether it's sensitive, and the washi it wears: when starting one,
/// and while it goes on.
class LiveLook extends StatelessWidget {
  const LiveLook({
    required this.visibility,
    required this.sensitive,
    required this.pack,
    required this.onVisibility,
    required this.onSensitive,
    required this.onPack,
    super.key,
  });

  final VisibilityEnum visibility;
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
        SegmentedButton<VisibilityEnum>(
          segments: [
            for (final visibility in [
              VisibilityEnum.public,
              VisibilityEnum.unlisted,
              VisibilityEnum.private,
            ])
              ButtonSegment(value: visibility, label: Text(visibility.label)),
          ],
          selected: {visibility},
          onSelectionChanged: (selection) => onVisibility(selection.first),
        ),
        const SizedBox(height: 8),
        Text(switch (visibility) {
          VisibilityEnum.public => tr('Listed under Live; published to the feed when you finish.'),
          VisibilityEnum.unlisted => tr('Only people with the link can follow along.'),
          _ => tr('Only you. Nobody can follow along.'),
        }, style: muted),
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

  /// Whether it's meant that way when others can watch from now on, or can't any more.
  Future<bool> _sureOfSight() async {
    final before = widget.session.visibility;
    if (_visibility == before) return true;
    if (_visibility == VisibilityEnum.public) {
      return surely(
        context,
        title: tr('Let everyone watch?'),
        action: tr('Make it public'),
        points: [
          (
            Icons.public_rounded,
            tr('Everyone can watch right away, also what’s on the timeline already.'),
          ),
          (Icons.notifications_active_outlined, tr('Your followers are told.')),
        ],
      );
    }
    if (_visibility != VisibilityEnum.private) return true;
    return surely(
      context,
      title: tr('Make it private?'),
      action: tr('Make it private'),
      points: [
        (Icons.visibility_off_outlined, tr('Whoever is watching can’t go on watching.')),
        (Icons.play_circle_outline_rounded, tr('You just go on with your session.')),
      ],
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    if (!canWear(ref, _pack, had: _had)) {
      if (!await offerPack(context, ref, _pack) || !mounted) return;
    }
    if (!await _sureOfSight() || !mounted) return;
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
