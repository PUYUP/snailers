import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../canvas/journal_sync.dart';
import '../live/application/live_outbox.dart';
import 'errand_rules.dart';
import 'kept_store.dart' show KeptAct;

/// Whether the server can be told right now, or something else has to get there first.
final errandGateProvider = Provider<Future<bool> Function(KeptAct act)>(
  (ref) => (act) async {
    switch (ErrandRules.way(act.path)) {
      // Its photos and notes go a way of their own, and nothing can be added once it's over.
      case ['live', final id, 'finish' || 'cancel']:
        int left() => [
          for (final moment in ref.read(liveOutboxProvider).waiting)
            if (moment.sessionId == id) moment,
        ].length;
        if (left() > 0) await ref.read(liveOutboxProvider.notifier).send();
        return left() == 0;
      // Made without a connection too, perhaps: it has to be there to be shown.
      case ['journal', 'made'] when act.body['usable'] != null:
        await ref.read(journalSyncProvider.notifier).now();
        return ref.read(journalSyncProvider) == JournalKept.saved;
      default:
        return true;
    }
  },
);
