import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/error_reports.dart';
import 'core/network/api_providers.dart' show neverByItself;
import 'core/storage/preferences.dart';
import 'features/kept/kept_collection.dart';
import 'features/kept/kept_store.dart' show deviceKept;
import 'features/live/application/live_outbox.dart';
import 'features/live/application/outbox_store.dart';
import 'features/modules/hobbies.dart';
import 'features/sound/sound_store.dart' show deviceSounds;
import 'features/sound/sounds.dart' show openSoundsProvider;

/// Starts a hobby's app, with what this device remembers already read: no flash of the
/// other theme.
Future<void> runSnailog(Hobby hobby) => reportingErrors(() => _run(hobby));

Future<void> _run(Hobby hobby) async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      retry: neverByItself,
      overrides: [
        hobbyProvider.overrideWithValue(hobby),
        openKeptProvider.overrideWithValue(deviceKept),
        outboxStoreProvider.overrideWithValue(deviceOutboxStore()),
        openSoundsProvider.overrideWithValue(deviceSounds()),
        preferencesProvider.overrideWithValue(preferences),
      ],
      child: const SnailogApp(),
    ),
  );
}
