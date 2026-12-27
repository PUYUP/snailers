import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

/// The shop this app was installed from: newer versions, and what people think of it.
abstract interface class AppStore {
  /// The number of a newer version this person can get now; null when there's none.
  Future<int?> newVersion();

  /// Gets it. The shop takes over the screen and starts the app again.
  Future<void> update();

  /// Lets the shop ask for a rating. It decides itself whether to show anything, and never
  /// says which.
  Future<void> askForRating();
}

/// Null where there's no shop to ask (the web), or not one that answers yet (iOS).
final appStoreProvider = Provider<AppStore?>(
  (_) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? const GooglePlay() : null,
);

class GooglePlay implements AppStore {
  const GooglePlay();

  @override
  Future<int?> newVersion() async {
    final info = await InAppUpdate.checkForUpdate();
    return switch (info.updateAvailability) {
      UpdateAvailability.updateAvailable ||
      UpdateAvailability.developerTriggeredUpdateInProgress => info.availableVersionCode,
      _ => null,
    };
  }

  @override
  Future<void> update() async {
    final info = await InAppUpdate.checkForUpdate(); // Play wants it asked right before
    if (info.immediateUpdateAllowed) {
      final result = await InAppUpdate.performImmediateUpdate();
      if (result != AppUpdateResult.inAppUpdateFailed) return;
    }
    // Not from inside the app (little room left, say): its page in Play explains why.
    await launchUrl(
      Uri.https('play.google.com', '/store/apps/details', {'id': info.packageName}),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Future<void> askForRating() async {
    final review = InAppReview.instance;
    if (await review.isAvailable()) await review.requestReview();
  }
}
