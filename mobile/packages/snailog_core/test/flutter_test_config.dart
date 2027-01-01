import 'dart:async';

import 'package:snailog_core/src/features/canvas/hand_pad.dart';

/// An empty line of a planner is for a pen to begin with. Most tests are about what's typed:
/// those about ink say so themselves.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  PenCase.startsByHand = false;
  await testMain();
}
