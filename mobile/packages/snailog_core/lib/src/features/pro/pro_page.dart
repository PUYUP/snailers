import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/brand.dart';
import '../../ui/confetti.dart';
import '../../ui/legal.dart';
import '../../ui/responsive.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../../config/app_config.dart';
import '../book/book_sample.dart';
import '../canvas/page_sample.dart';
import '../collection/presentation/item_steps.dart' show itemBar;
import '../live/application/live_providers.dart' show liveActionsProvider;
import '../profile/presentation/color_preview.dart' show WashiRoll;
import '../profile/presentation/home_page.dart' show meProvider;
import '../share/share_look.dart';
import '../sound/cloud/cloud.dart';
import '../sound/cloud/where_it_is.dart';
import '../sound/sound_panel.dart' show soundWave;
import '../sound/sound_widgets.dart' show WavePainter;
import '../video/cloud/video_cloud.dart' show videoCloudProvider;
import '../video/video_controls.dart' show videoIsThereProvider;
import 'journal_drawing.dart';
import 'pro_entry.dart' show storeName;
import 'pro_status.dart';
import 'pro_store.dart';
import 'sound_plan.dart';
import '../../ui/packs/pack.dart';
import '../../i18n/dates.dart';
import '../../i18n/tr.dart';

/// What snailog PRO adds and buying it; for a member, how it's doing.
class ProPage extends ConsumerWidget {
  const ProPage({this.sound = false, super.key});

  /// They come for PRO + Recording.
  final bool sound;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(proProvider)) {
    final pro? when pro.member && (pro.sound || !pro.soundOnSale || !sound) => _Member(pro),
    final pro => _Selling(pro, sound: sound),
  };
}

TextStyle? _bold(TextStyle? style) => style?.copyWith(fontWeight: FontWeight.w800);

class _Selling extends ConsumerStatefulWidget {
  const _Selling(this.pro, {required this.sound});

  /// Null: not known yet.
  final Pro? pro;
  final bool sound;

  @override
  ConsumerState<_Selling> createState() => _SellingState();
}

class _SellingState extends ConsumerState<_Selling> {
  ProPlan _plan = ProPlan.yearly;
  late bool _sound = widget.sound;

  /// Has PRO already, and looks at what comes on top.
  bool get _more => widget.pro?.member ?? false;
  bool _busy = false;

  /// [ask] the store, then the server; [nothing] to say when that made no member of them.
  Future<void> _with(
    Future<bool> Function(ProStore store) ask,
    String nothing, {
    bool sound = false,
  }) async {
    final store = ref.read(proStoreProvider);
    if (store == null || _busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final overlay = Navigator.of(context, rootNavigator: true).context;
    final pro = ref.read(proProvider.notifier);
    void say(String words) => messenger.showSnackBar(SnackBar(content: Text(words)));
    setState(() => _busy = true);
    try {
      pro.storeUsed();
      if (!await ask(store)) return;
      if (await pro.confirm(sound: sound)) {
        if (overlay.mounted) celebrate(overlay);
      } else {
        say(nothing);
      }
    } on ProStoreException catch (error) {
      say(error.message);
    } on Object catch (error, trace) {
      debugPrint('The store failed: $error\n$trace');
      say(tr('That didn’t work. Try again in a moment.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _buy(ProOffer offer) => _with(
    (store) => store.buy(widget.pro!.customer, offer),
    tr('Thank you! The store is still confirming it; snailog PRO starts by itself.'),
    sound: _sound,
  );

  void _restore() => _with((store) async {
    await store.restore(widget.pro!.customer);
    return true;
  }, tr('There’s no running snailog PRO on this store account.'));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final store = ref.watch(proStoreProvider) != null;
    final customer = widget.pro?.customer;
    final both = widget.pro?.soundOnSale ?? false;
    final sound = both && _sound;
    return Scaffold(
      body: DottedPage(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: readable(context, const EdgeInsets.fromLTRB(20, 8, 20, 40), max: 520),
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: tr('Close'),
                  style: IconButton.styleFrom(
                    backgroundColor: theme.colorScheme.surfaceContainerLow,
                    fixedSize: const Size.square(44),
                  ),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
              if (sound) const SoundCollage() else const _Collage(),
              const SizedBox(height: 22),
              Center(child: Brand(sound ? tr('snailog PRO + Recording') : 'snailog PRO', size: 34)),
              const SizedBox(height: 6),
              if (sound)
                Text(
                  tr('Keep the sound of your journaling, all of it.'),
                  textAlign: TextAlign.center,
                  style: _bold(theme.textTheme.bodyLarge),
                ),
              Text(
                sound
                    ? tr(
                        'The strokes of a pen, a page being turned, rain outside the window. Play it again whenever you like, and be back in that afternoon.',
                      )
                    : tr('More ways to show what you make, and you keep the snail going.'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(color: quiet),
              ),
              const SizedBox(height: 24),
              if (both && !_more) ...[
                _Levels(
                  sound: sound,
                  onChanged: _busy ? null : (sound) => setState(() => _sound = sound),
                ),
                const SizedBox(height: 16),
              ],
              if (store && customer != null)
                _Plans(
                  sound: sound,
                  more: _more,
                  customer: customer,
                  chosen: _plan,
                  busy: _busy,
                  onChosen: (plan) => setState(() => _plan = plan),
                  onBuy: _buy,
                )
              else if (store)
                OutlinedButton(
                  onPressed: () => ref.read(proProvider.notifier).refresh(),
                  child: Text(tr('See the prices')),
                )
              else
                Text(
                  tr(
                    'You get it in the snailog app from Google Play. After that it works here too.',
                  ),
                  textAlign: TextAlign.center,
                  style: _bold(theme.textTheme.bodyLarge),
                ),
              const SizedBox(height: 44),
              if (sound) const SoundAdds() else const _Adds(),
              const SizedBox(height: 40),
              Text(
                sound ? tr('Nothing is lost') : tr('Always free'),
                textAlign: TextAlign.center,
                style: AppTheme.handwritten(fontSize: 34, color: theme.colorScheme.onSurface),
              ),
              const SizedBox(height: 6),
              Text(
                sound
                    ? tr(
                        'If you stop, you can still play and download what’s in the cloud. Recording stays free.',
                      )
                    : tr(
                        'Unlimited creations, photos, materials and tools. Live sessions too. If you stop PRO, everything you made stays yours.',
                      ),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: quiet),
              ),
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (store && customer != null)
                    TextButton(
                      onPressed: _busy ? null : _restore,
                      child: Text(tr('Restore purchase')),
                    ),
                  TextButton(onPressed: openTerms, child: Text(tr('Terms'))),
                  TextButton(onPressed: openPrivacy, child: Text(tr('Privacy'))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// PRO, or PRO + Recording.
class _Levels extends StatelessWidget {
  const _Levels({required this.sound, required this.onChanged});

  final bool sound;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(32),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Row(
          children: [
            for (final (here, label) in [(false, 'PRO'), (true, tr('PRO + Recording'))])
              Expanded(
                child: Semantics(
                  inMutuallyExclusiveGroup: true,
                  checked: here == sound,
                  child: Material(
                    key: Key(here ? 'level-sound' : 'level-pro'),
                    color: here == sound
                        ? AppTheme.lit(context, AppTheme.butter)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(27),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onChanged == null ? null : () => onChanged!(here),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: _bold(theme.textTheme.titleMedium)
                              ?.copyWith(color: here == sound ? AppTheme.ink : null),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Plans extends ConsumerWidget {
  const _Plans({
    required this.sound,
    required this.more,
    required this.customer,
    required this.chosen,
    required this.busy,
    required this.onChosen,
    required this.onBuy,
  });

  final bool sound;

  /// In place of the PRO they have.
  final bool more;
  final String customer;
  final ProPlan chosen;
  final bool busy;
  final ValueChanged<ProPlan> onChosen;
  final ValueChanged<ProOffer> onBuy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final what = (customer: customer, sound: sound);
    final asked = ref.watch(proOffersProvider(what));
    if (asked.isLoading) {
      return const SizedBox(
        height: 260,
        child: Center(
          child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6)),
        ),
      );
    }
    final offers = asked.value ?? const [];
    if (offers.isEmpty) {
      return Column(
        children: [
          Text(
            switch (asked.error) {
              ProStoreException(:final message) => message,
              _ => tr('The store isn’t selling it right now.'),
            },
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: () => ref.invalidate(proOffersProvider(what)),
            child: Text(tr('Try again')),
          ),
        ],
      );
    }
    final offer = offers.firstWhere((offer) => offer.plan == chosen, orElse: () => offers.first);
    double? amount(ProPlan plan) => offers.where((offer) => offer.plan == plan).firstOrNull?.amount;
    final (yearly, monthly) = (amount(ProPlan.yearly), amount(ProPlan.monthly));
    final saves = yearly == null || monthly == null || monthly <= 0
        ? 0
        : ((1 - yearly / (12 * monthly)) * 100).floor();
    final paid = '${offer.price} ${offer.plan.each}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final one in offers) ...[
          _PlanCard(
            offer: one,
            chosen: one == offer,
            note: switch (one.plan) {
              ProPlan.yearly => saves > 0 ? tr('Save {saves}%', {'saves': saves}) : null,
              ProPlan.monthly => tr('Stop any time'),
            },
            onTap: busy ? null : () => onChosen(one.plan),
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 6),
        FilledButton(
          key: const Key('buy-pro'),
          onPressed: busy ? null : () => onBuy(offer),
          child: Text(
            busy
                ? tr('One moment…')
                : offer.trialDays > 0
                ? tr('Try {trialDays} days for free', {'trialDays': offer.trialDays})
                : sound
                ? tr('Get PRO + Recording')
                : tr('Get snailog PRO'),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          offer.trialDays > 0
              ? tr('Free until {day}, then {paid}. Cancel before then and you pay nothing.', {
                  'day': dayAndYear(context, DateTime.now().add(Duration(days: offer.trialDays))),
                  'paid': paid,
                })
              : tr('{paid}, renewed by itself until you stop it.', {'paid': paid}),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (more) ...[
          const SizedBox(height: 8),
          Text(
            tr('It takes the place of your PRO. What’s left of that is added as time.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.offer,
    required this.chosen,
    required this.note,
    required this.onTap,
  });

  final ProOffer offer;
  final bool chosen;
  final String? note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = chosen ? AppTheme.ink : colors.onSurface;
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: chosen ? AppTheme.ink : colors.onSurfaceVariant,
    );
    final title = _bold(theme.textTheme.titleMedium)?.copyWith(color: ink);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: Material(
        key: Key('plan-${offer.plan.name}'),
        color: chosen ? AppTheme.lit(context, AppTheme.butter) : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: chosen ? colors.onSurface : colors.outline,
            width: chosen ? 2.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(
              children: [
                Icon(
                  chosen ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 28,
                  color: chosen ? AppTheme.ink : colors.outline,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(offer.plan.label, style: title),
                      if (note case final note?) Text(note, style: quiet),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 128),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(offer.price, style: title?.copyWith(fontSize: 20)),
                        Text(offer.plan.each, style: quiet),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A film of a page being made, between two prints of it.
class _Collage extends StatelessWidget {
  const _Collage();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      child: FittedBox(
        child: SizedBox(
          width: 350,
          height: 266,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (left, step, angle) in const [(6.0, 1, -8.0), (216.0, 3, 8.0)])
                Positioned(
                  left: left,
                  top: 46,
                  child: Transform.rotate(
                    angle: angle * math.pi / 180,
                    child: Container(
                      width: 126,
                      height: 170,
                      padding: const EdgeInsets.fromLTRB(7, 7, 7, 14),
                      decoration: const BoxDecoration(
                        color: AppTheme.print,
                        boxShadow: paperShadow,
                      ),
                      child: JournalDrawing(step: step),
                    ),
                  ),
                ),
              Positioned(
                left: 92,
                top: 12,
                child: Transform.rotate(
                  angle: -0.03,
                  child: Container(
                    width: 170,
                    height: 234,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.ink,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: paperShadow,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const JournalDrawing(),
                          Center(
                            child: Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.tertiary,
                                shape: BoxShape.circle,
                                boxShadow: paperShadow,
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                size: 34,
                                color: AppTheme.ink,
                              ),
                            ),
                          ),
                          Positioned(
                            left: 12,
                            right: 12,
                            bottom: 10,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: const LinearProgressIndicator(
                                value: 0.6,
                                minHeight: 5,
                                color: AppTheme.orange,
                                backgroundColor: Color(0xCCFFFFFF),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 130,
                top: 0,
                child: Transform.rotate(
                  angle: -0.05,
                  child: const WashiTape(color: Color(0xFFA08BE0), pattern: WashiPattern.dots),
                ),
              ),
              const Positioned(left: 232, bottom: 0, child: Snail(width: 88)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// What it adds, a sheet of paper for each.
class _Adds extends StatelessWidget {
  const _Adds();

  @override
  Widget build(BuildContext context) => Column(
    spacing: 40,
    children: [
      if (AppConfig.journalCanvas)
        _Sheet(
          right: true,
          tape: const Color(0xFF8FC3D0),
          pattern: WashiPattern.dots,
          title: tr('A journal without end'),
          words: tr(
            'No washi ever runs out. Your own layouts, washi, paper, ink and postage stamps too. And a PDF of your journal to print.',
          ),
          child: const ExcludeSemantics(child: PageSample()),
        ),
      _Sheet(
        color: AppTheme.butter,
        tape: const Color(0xFFF2937E),
        pattern: WashiPattern.stripes,
        title: tr('30 videos a month'),
        words: tr(
          'Every live session becomes a film, without the snailog logo. Free has 2 a month.',
        ),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: AppTheme.ink, borderRadius: BorderRadius.circular(14)),
          child: Row(
            spacing: 7,
            children: [
              for (var step = 1; step <= 4; step++)
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 0.73,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: JournalDrawing(step: step),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      _Sheet(
        tape: const Color(0xFFF5B63F),
        pattern: WashiPattern.dots,
        title: tr('Heard by others'),
        words: tr('Let others hear excerpts of everything you make. Free has 2 creations a month.'),
        child: const ExcludeSemantics(child: _Heard()),
      ),
      _Sheet(
        color: AppTheme.sage,
        tape: const Color(0xFFF2937E),
        pattern: WashiPattern.hearts,
        right: true,
        title: tr('Washi for every moment'),
        words: tr(
          '{length} packs of tape and paper, from Batik to Birthday. Each creation keeps the one it was made in.',
          {'length': WashiPack.all.length},
        ),
        child: Row(
          spacing: 8,
          children: [
            for (final id in const ['batik', 'birthday', 'japan', 'christmas'])
              Expanded(child: _PackSwatch(WashiPack.of(id))),
          ],
        ),
      ),
      _Sheet(
        tape: const Color(0xFFF5B63F),
        pattern: WashiPattern.stripes,
        title: tr('Your journal, printed'),
        words: tr(
          'A month or a year as a book: a PDF in A5 for the printer or a gift. Looking inside is free.',
        ),
        child: const ExcludeSemantics(child: BookSample()),
      ),
      _Sheet(
        right: true,
        tape: const Color(0xFFA7C98B),
        pattern: WashiPattern.gingham,
        title: tr('Every share look'),
        words: tr('Washi is free. PRO adds the others, and new ones as they come.'),
        child: Row(
          spacing: 10,
          children: [
            for (final look in ShareLook.values.where((look) => look.pro))
              Expanded(
                child: Column(
                  spacing: 8,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: FittedBox(
                        child: LookBackdrop(
                          look: look,
                          size: const Size(250, 320),
                          paper: sharePapers[2],
                          child: Center(
                            child: FramedPhoto(
                              look: look,
                              size: const Size(150, 190),
                              tape: sharePapers.first.$2,
                              child: const JournalDrawing(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    FittedBox(child: Text(look.label, style: _bold(_small(context)))),
                  ],
                ),
              ),
          ],
        ),
      ),
      _Sheet(
        color: AppTheme.lilac,
        tape: const Color(0xFFF5B63F),
        pattern: WashiPattern.dots,
        title: tr('Where it all went'),
        words: tr('What you spent per shop, what each creation cost, any days you like.'),
        child: Column(
          spacing: 12,
          children: [
            for (final (shop, share) in [
              (tr('Paper shop'), 1.0),
              (tr('Market'), 0.72),
              (tr('Online'), 0.2),
            ])
              Builder(
                builder: (context) => Row(
                  children: [
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(92),
                      child: Text(shop, style: _bold(_small(context))),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: share,
                          minHeight: 12,
                          color: const Color(0xFF6B55B5).of(context),
                          backgroundColor: const Color(0x1A2B211B),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      _Sheet(
        color: AppTheme.rose,
        tape: const Color(0xFF8CC3CC),
        pattern: WashiPattern.stripes,
        right: true,
        title: tr('Your own colors'),
        words: tr(
          'Six palettes for the whole app, each with its own dark side, or a mix of yours.',
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final size = math.min(48.0, (box.maxWidth - 6 * 6) / 7);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final palette in AppPalette.all) WashiRoll(palette.button, size: size),
                WashiRoll.wheel(size: size),
              ],
            );
          },
        ),
      ),
    ],
  );

  static TextStyle? _small(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 15);
}

class _Heard extends StatelessWidget {
  const _Heard();

  @override
  Widget build(BuildContext context) => Row(
    spacing: 14,
    children: [
      const Shell(size: 46),
      Expanded(
        child: SizedBox(
          height: 46,
          child: CustomPaint(
            painter: WavePainter([
              for (var i = 0; i < 40; i++)
                0.15 + 0.8 * (math.sin(i * 1.3) * math.cos(i * 0.4)).abs(),
            ], color: soundWave(context)),
          ),
        ),
      ),
    ],
  );
}

class _PackSwatch extends StatelessWidget {
  const _PackSwatch(this.pack);

  final WashiPack pack;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: ColoredBox(
      color: pack.paper,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: LayoutBuilder(
          builder: (context, box) => Column(
            spacing: 6,
            children: [
              for (final (index, tape) in pack.tapes.take(3).indexed)
                Transform.rotate(
                  angle: index.isEven ? -0.03 : 0.02,
                  child: PackStrip(tape, width: box.maxWidth, height: 19),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A sheet a little askew. Coloured paper stays light in the dark, so its words stay dark.
class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.tape,
    required this.pattern,
    required this.title,
    required this.words,
    required this.child,
    this.color,
    this.right = false,
  });

  final Color? color;
  final Color tape;
  final WashiPattern pattern;
  final bool right;
  final String title;
  final String words;
  final Widget child;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: (right ? 0.5 : -0.5) * math.pi / 180,
    child: TapedSheet(
      color: color,
      tape: tape,
      pattern: pattern,
      tapeAt: right ? Alignment.topRight : Alignment.topLeft,
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 22),
      child: Theme(
        data: color == null ? Theme.of(context) : AppTheme.onPaper(context),
        child: Builder(
          builder: (context) {
            final theme = Theme.of(context);
            return DefaultTextStyle.merge(
              style: TextStyle(color: theme.colorScheme.onSurface),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: _bold(theme.textTheme.titleLarge)),
                  const SizedBox(height: 4),
                  Text(
                    words,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  child,
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}

final _videosProvider = FutureProvider.autoDispose<VideoAllowance>(
  (ref) => ref.watch(liveActionsProvider).videoAllowance(),
);

class _Member extends ConsumerWidget {
  const _Member(this.pro);

  final Pro pro;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final name = ref.watch(meProvider).value?.name.trim().split(' ').first ?? '';
    final videos = ref.watch(_videosProvider).value;
    final plan = ProPlan.values.asNameMap()[pro.plan];
    final (cloud, videoCloud) = (ref.watch(cloudProvider), ref.watch(videoCloudProvider));
    final manage = switch (pro.store) {
      'play_store' => 'https://play.google.com/store/account/subscriptions',
      'app_store' || 'mac_app_store' => 'https://apps.apple.com/account/subscriptions',
      _ => null,
    };
    return Scaffold(
      appBar: itemBar(context, title: 'snailog PRO'),
      body: DottedPage(
        child: ListView(
          padding: readable(context, const EdgeInsets.fromLTRB(20, 26, 20, 40), max: 520),
          children: [
            Transform.rotate(
              angle: -0.01,
              child: TapedSheet(
                color: AppTheme.butter,
                tape: const Color(0xFFA08BE0),
                pattern: WashiPattern.dots,
                padding: const EdgeInsets.fromLTRB(22, 34, 22, 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name.isEmpty
                                ? tr('Thank you!')
                                : tr('Thank you, {name}!', {'name': name}),
                            style: AppTheme.handwritten(
                              fontSize: 38,
                              height: 1,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                        const Snail(width: 92),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      tr('You help keep snailog running, for everyone.'),
                      style: theme.textTheme.bodyLarge?.copyWith(color: AppTheme.ink),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 44),
            TapedSheet(
              tape: const Color(0xFFA7C98B),
              pattern: WashiPattern.gingham,
              tapeAt: Alignment.topRight,
              child: Column(
                children: [
                  if (videos case VideoAllowance(:final limit?, :final used)) ...[
                    _Line(
                      tr('Videos this month'),
                      tr('{used} of {limit}', {'used': used, 'limit': limit}),
                      strong: true,
                    ),
                    _Squares(used: used, of: limit),
                    const SizedBox(height: 20),
                    const DashedRule(),
                  ],
                  if (pro.sound) ...[
                    _Line(
                      tr('Sound in the cloud'),
                      tr('{used} of {limit} hours', {
                        'used': cloudHours(cloud.usedMs),
                        'limit': cloudHours(cloud.mostMs),
                      }),
                    ),
                    const DashedRule(),
                    if (ref.watch(videoIsThereProvider)) ...[
                      _Line(
                        tr('Videos in the cloud'),
                        tr('{used} of {limit} hours', {
                          'used': cloudHours(videoCloud.usedMs),
                          'limit': cloudHours(videoCloud.mostMs),
                        }),
                      ),
                      const DashedRule(),
                    ],
                  ],
                  if (plan != null) ...[
                    _Line(
                      tr('Plan'),
                      pro.sound ? '${tr('PRO + Recording')} · ${plan.label}' : plan.label,
                    ),
                    const DashedRule(),
                  ],
                  if (pro.until case final until?)
                    _Line(
                      !pro.renews
                          ? tr('Yours until')
                          : pro.trial
                          ? tr('Free until')
                          : tr('Renews on'),
                      dayAndYear(context, until.toLocal()),
                    ),
                ],
              ),
            ),
            if (!pro.sound && pro.soundOnSale) ...[const SizedBox(height: 40), const _MoreSound()],
            if (manage != null) ...[
              const SizedBox(height: 28),
              OutlinedButton(
                onPressed: () => launchUrl(Uri.parse(manage), mode: LaunchMode.externalApplication),
                child: Text(tr('Manage in {storeName}', {'storeName': storeName(pro.store)})),
              ),
              const SizedBox(height: 12),
              Text(
                tr('Changing or stopping your plan happens there.'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// For a member of PRO: what else there is.
class _MoreSound extends StatelessWidget {
  const _MoreSound();

  @override
  Widget build(BuildContext context) => _Sheet(
    color: AppTheme.lilac,
    tape: const Color(0xFFF5B63F),
    pattern: WashiPattern.stripes,
    title: tr('PRO + Recording'),
    words: tr('Your full recordings are kept in the cloud.'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        const ExcludeSemantics(child: _Heard()),
        FilledButton(
          key: const Key('see-sound'),
          onPressed: () => seeSoundPlan(context),
          child: Text(tr('See PRO + Recording')),
        ),
      ],
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.what, this.value, {this.strong = false});

  final String what;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          spacing: 12,
          children: [
            Expanded(child: Text(what, style: _bold(strong ? text.titleMedium : text.titleSmall))),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: strong ? _bold(text.titleSmall) : text.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small square for each video, filled once it's made.
class _Squares extends StatelessWidget {
  const _Squares({required this.used, required this.of});

  final int used;
  final int of;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) {
        const across = 15, gap = 5.0;
        final size = ((box.maxWidth - gap * (across - 1)) / across).floorToDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var n = 0; n < of; n++)
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: n < used
                      ? Theme.of(context).colorScheme.tertiary
                      : Theme.of(context).colorScheme.outline.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
          ],
        );
      },
    ),
  );
}
