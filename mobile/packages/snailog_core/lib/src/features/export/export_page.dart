import 'dart:async';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:snailog_api/api_v1.dart' show ExportClient;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/network/api_errors.dart';
import '../../core/network/api_providers.dart' show snailogApiProvider;
import '../../i18n/tr.dart';
import '../../ui/responsive.dart';
import '../book/book_maker.dart' show openBookFileProvider, shareBookProvider;
import '../canvas/canvas_page.dart' show madePictureProvider;
import '../canvas/editor.dart' show notKept;
import '../canvas/shelf.dart' show Shelf;
import '../home/home_order.dart' show hasDigitalProvider;
import 'everything.dart';

final exportApiProvider = Provider<ExportClient>((ref) => ref.watch(snailogApiProvider).export2);

/// Everything of mine in one file, to keep somewhere else: [Everything] makes it as long as
/// this page is open.
class ExportPage extends ConsumerStatefulWidget {
  const ExportPage({super.key});

  @override
  ConsumerState<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends ConsumerState<ExportPage> {
  final _button = GlobalKey();

  /// The one that's being made, or that waits to go on.
  Everything? _all;
  Gathered? _so;
  bool _making = false;
  String? _wrong;
  ({XFile file, int size, int missing})? _made;

  @override
  void dispose() {
    if (_making) _awake(false);
    unawaited(_all?.stop());
    super.dispose();
  }

  void _awake(bool on) => unawaited(WakelockPlus.toggle(enable: on).catchError((Object _) {}));

  Everything _begin() {
    final api = ref.read(exportApiProvider);
    return Everything(
      ask: (after) => api.exportRetrieve(after: after),
      photo: ref.read(madePictureProvider),
      open: ref.read(openBookFileProvider),
      journals: ref.read(hasDigitalProvider) ? Shelf.open : null,
      onGathered: (so) {
        if (mounted && _making) setState(() => _so = so);
      },
    );
  }

  Future<void> _make() async {
    final all = _all ??= _begin();
    bool over() => !mounted || all != _all;
    setState(() {
      _making = true;
      _wrong = null;
    });
    _awake(true);
    try {
      final file = await all.run();
      if (file == null || over()) return;
      final size = await file.length();
      if (over()) return;
      _all = null;
      _made = (file: file, size: size, missing: all.missing.length);
    } on Object catch (error, trace) {
      debugPrint('Gathering everything failed: $error\n$trace');
      if (over()) return;
      _wrong = error is DioException ? describeApiError(error) : notKept;
    }
    _awake(false);
    setState(() => _making = false);
    if (_made != null) await _hand();
  }

  void _stop() {
    unawaited(_all?.stop());
    if (_making) _awake(false);
    setState(() {
      _all = null;
      _so = null;
      _wrong = null;
      _making = false;
    });
  }

  Future<void> _hand() async {
    final box = _button.currentContext?.findRenderObject() as RenderBox?;
    try {
      await ref.read(shareBookProvider)(
        _made!.file,
        Everything.name,
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object catch (error) {
      debugPrint('Sharing the file failed: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('Something went wrong.'))));
    }
  }

  static String _sized(int bytes) => bytes < 1 << 20
      ? '${(bytes / 1024).ceil()} KB'
      : '${(bytes / (1 << 20)).toStringAsFixed(bytes < 10 << 20 ? 1 : 0)} MB';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strong = theme.textTheme.titleMedium;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    Widget said(String text, TextStyle? style) =>
        Text(text, textAlign: TextAlign.center, style: style);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Download my data'))),
      body: ListView(
        padding: readable(context, const EdgeInsets.fromLTRB(24, 28, 24, 32), max: 460),
        children: [
          Icon(
            _made == null ? Icons.folder_zip_outlined : Icons.task_alt_rounded,
            size: 64,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 20),
          if (_made case final made?) ...[
            said('${Everything.name} · ${_sized(made.size)}', strong),
            const SizedBox(height: 8),
            said(tr('Share it, or save it to your phone.'), muted),
            if (made.missing > 0) ...[
              const SizedBox(height: 8),
              said(
                tr(
                  'Not everything could be fetched: {count}. What’s missing is listed in README.txt.',
                  {'count': made.missing},
                ),
                muted,
              ),
            ],
            const SizedBox(height: 28),
            FilledButton(key: _button, onPressed: _hand, child: Text(tr('Save or share'))),
          ] else if (_making || _wrong != null) ...[
            said(switch (_so) {
              (what: Gathering.photos, :final at, :final of, part: _) => tr(
                'Photo {x} of {count}',
                {'x': at < of ? at + 1 : of, 'count': of},
              ),
              (what: Gathering.pages, :final at, :final of, part: _) => tr(
                'Making page {x} of {count}',
                {'x': at + 1, 'count': of},
              ),
              _ => tr('Getting your lists…'),
            }, strong),
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: _so?.part ?? 0,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
            ),
            const SizedBox(height: 14),
            if (_wrong case final wrong?) ...[
              said(wrong, TextStyle(color: theme.colorScheme.error)),
              const SizedBox(height: 28),
              FilledButton(onPressed: _make, child: Text(tr('Continue'))),
            ] else
              said(tr('Keep snailog open until it’s done.'), muted),
            const SizedBox(height: 10),
            TextButton(onPressed: _stop, child: Text(tr('Stop'))),
          ] else ...[
            said(
              tr(
                'Everything you keep here in one ZIP file: your lists as spreadsheets, your photos, and the pages of your digital journals. It’s free, and stays yours.',
              ),
              theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 28),
            FilledButton(onPressed: _make, child: Text(tr('Make the file'))),
          ],
        ],
      ),
    );
  }
}
