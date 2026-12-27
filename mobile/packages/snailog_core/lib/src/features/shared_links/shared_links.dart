import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../routing/router.dart';

/// Where in the app a link someone shared leads: snailog.com/journal/@handle, or
/// `snailog.com/journal/p/<id>`. Null for anything else.
String? sharedRoute(Uri link) =>
    switch (link.pathSegments.where((part) => part.isNotEmpty).toList()) {
      [_, final maker] when maker.length > 1 && maker.startsWith('@') => Routes.author(
        maker.substring(1).toLowerCase(),
      ),
      [_, 'p', final id] => Routes.shared(id),
      _ => null,
    };

/// Links that open the app. They wait until someone is signed in and the app has settled,
/// then open on top of the page that's there, so nothing being made is lost.
class SharedLinks {
  SharedLinks({String? openedWith}) {
    final link = Uri.tryParse(openedWith ?? '');
    _waiting = link == null ? null : sharedRoute(link);
    startedApp = _waiting != null;
  }

  /// The app was opened with one.
  late final bool startedApp;
  String? _waiting;
  GoRouter? _router;

  /// Whether it was one of ours.
  bool receive(Uri link) {
    final route = sharedRoute(link);
    if (route == null) return false;
    _waiting = route;
    _deliver();
    return true;
  }

  void deliverTo(GoRouter router) {
    _router = router;
    router.routerDelegate.addListener(_deliver);
  }

  /// Where nobody is signed in yet.
  static const _outside = {
    '',
    Routes.splash,
    Routes.welcome,
    Routes.signIn,
    Routes.signUp,
    Routes.verifyEmail,
    Routes.resetPassword,
  };

  void _deliver() {
    final router = _router;
    if (_waiting == null || router == null) return;
    if (_outside.contains(router.routerDelegate.currentConfiguration.uri.path)) return;
    final route = _waiting!;
    _waiting = null;
    // Not while the router is still telling where it went.
    scheduleMicrotask(() => unawaited(router.push(route)));
  }

  void dispose() => _router?.routerDelegate.removeListener(_deliver);
}

final sharedLinksProvider = Provider<SharedLinks>((ref) {
  final links = SharedLinks(openedWith: PlatformDispatcher.instance.defaultRouteName);
  ref.onDispose(links.dispose);
  return links;
});
