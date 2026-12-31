import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'core/network/api_providers.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/canvas/journal_sync.dart';
import 'features/comments/application/conversation.dart';
import 'features/canvas/shelf.dart' show Shelf;
import 'features/kept/errand_echo.dart';
import 'features/kept/kept_collection.dart';
import 'features/live/application/live_outbox.dart';
import 'features/modules/hobbies.dart';
import 'features/modules/presentation/module_scope.dart';
import 'features/news/whats_new.dart';
import 'features/notifications/application/push_service.dart';
import 'features/pro/pro_status.dart';
import 'features/shared_links/shared_links.dart';
import 'features/sound/sound_recorder.dart';
import 'features/sound/cloud/cloud.dart';
import 'features/video/cloud/video_cloud.dart';
import 'features/sound/share/sharing.dart';
import 'features/sound/two/arrivals.dart';
import 'features/sound/two/passing.dart';
import 'features/sound/two/second_phone.dart';
import 'features/sound/two/second_phone_page.dart';
import 'features/welcome/welcomed.dart';
import 'i18n/language.dart';
import 'i18n/tr.dart';
import 'routing/router.dart';
import 'theme/app_theme.dart';
import 'theme/palette_choice.dart';
import 'theme/theme_mode.dart';
import 'ui/net_picture.dart';
import 'ui/unfinished.dart';
import 'features/packs/pack_choice.dart';
import 'ui/packs/pack.dart';

/// A snailog app. Its hobby comes from [hobbyProvider], which each app overrides.
class SnailogApp extends ConsumerStatefulWidget {
  const SnailogApp({super.key});

  @override
  ConsumerState<SnailogApp> createState() => _SnailogAppState();
}

class _SnailogAppState extends ConsumerState<SnailogApp> with WidgetsBindingObserver {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Before the router listens, so shared links come here first.
    WidgetsBinding.instance.addObserver(this);
    final router = ref.read(routerProvider);
    ref.read(sharedLinksProvider).deliverTo(router);
    Shelf.account = () => accountOf(ref.read(tokenStorageProvider));
    // Push notifications start once someone is signed in (also when the app opens
    // signed in); signing out stops them (AuthController.signOut).
    ref.listenManual(authControllerProvider, (before, next) {
      if (next.value == AuthStatus.signedIn) {
        ref.read(welcomedProvider.notifier).done(); // whoever was here before it, too
        // Known without having asked: they were signed in when the app was opened.
        final already = !(before?.hasValue ?? false);
        ref.read(newsProvider.notifier).signedIn(already: already);
        ref.read(pushServiceProvider).start();
        ref.read(liveOutboxProvider.notifier).resume();
        ref.read(proProvider.notifier).refresh();
        ref.read(journalSyncProvider.notifier).start();
        unawaited(ref.read(keptProvider.notifier).start());
        _sounds();
      } else if (next.hasValue) {
        _lookedInCloud = null;
        ref.read(journalSyncProvider.notifier).stop();
        unawaited(ref.read(soundRecorderProvider.notifier).stop());
        ref.read(secondPhoneProvider.notifier).leave();
        unawaited(ref.read(keptProvider.notifier).signedOut());
        unawaited(ref.read(liveOutboxProvider.notifier).signedOut());
        ref.read(unfinishedProvider).forgetAll();
        ref.invalidate(conversationProvider);
        // Signing out did that already; a session can also just be over.
        ref.read(pushServiceProvider).stop(over: true);
      }
    }, fireImmediately: true);
    ref.listenManual(languageProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) rebuildAll(context);
      });
      ref.read(pushServiceProvider).speak();
    });
    ref.listenManual(errandEchoProvider, (_, _) {});
    // There's a connection again: the digital journals go now, and not at their own next try.
    ref.listenManual(keptProvider.select((now) => now.offline), (before, offline) {
      if (!(before ?? false) || offline) return;
      unawaited(ref.read(journalSyncProvider.notifier).now());
      _sounds(sure: true);
    });
    ref.listenManual(secondPhoneProvider.select((now) => now.phase), (before, phase) {
      if (before != SecondPhase.none || phase != SecondPhase.asked) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final pages = router.routerDelegate.navigatorKey.currentState;
        if (pages == null) return ref.read(secondPhoneProvider.notifier).leave();
        unawaited(pages.push(SecondPhonePage.route()));
      });
    });
    // Perhaps back from the store, where the plan was changed.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (ref.read(authControllerProvider).value == AuthStatus.signedIn) {
          ref.read(proProvider.notifier).refresh();
          ref.read(journalSyncProvider.notifier).start();
          ref.read(pushServiceProvider).start();
          unawaited(ref.read(keptProvider.notifier).start());
          _sounds();
        }
      },
      onPause: () => ref.read(keptProvider.notifier).pause(),
    );
  }

  /// What was recorded with two phones gets to where it belongs, and what others may hear to
  /// them; and perhaps this one is needed.
  void _sounds({bool sure = false}) {
    unawaited(ref.read(arrivalsProvider.notifier).start());
    unawaited(ref.read(passingProvider.notifier).go());
    unawaited(ref.read(secondPhoneProvider.notifier).look());
    unawaited(ref.read(sharingProvider.notifier).go());
    final now = DateTime.now(), before = _lookedInCloud;
    // Back after a moment in another app nothing is new there, and what's recorded here says so
    // by itself. What waits for something doesn't wait for this.
    if (!sure &&
        before != null &&
        now.difference(before) < const Duration(minutes: 2) &&
        ref.read(cloudProvider).stop == null &&
        ref.read(videoCloudProvider).hold == null) {
      return;
    }
    _lookedInCloud = now;
    unawaited(ref.read(cloudProvider.notifier).go());
    unawaited(ref.read(videoCloudProvider.notifier).go());
  }

  DateTime? _lookedInCloud;

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async =>
      ref.read(sharedLinksProvider).receive(routeInformation.uri);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hobby = ref.watch(hobbyProvider);
    final palette = ref.watch(paletteProvider);
    final pack = ref.watch(packProvider);
    final language = ref.watch(languageProvider);
    return MaterialApp.router(
      title: hobby.appName,
      debugShowCheckedModeBanner: !AppConfig.isProduction,
      theme: AppTheme.light(palette),
      darkTheme: AppTheme.dark(palette),
      locale: language.locale,
      supportedLocales: [for (final language in AppLanguage.values) language.locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
      // Every page knows the app's hobby: lists, names and new items follow it.
      // The phone's own bars take the colour of the page, also where there's no top bar.
      builder: (context, child) {
        final theme = Theme.of(context);
        final dark = theme.brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: theme.scaffoldBackgroundColor,
            systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          ),
          child: PictureScope(
            find: ref.read(keptProvider.notifier).picture,
            child: ModuleScope(
              hobby: hobby,
              child: PackScope(pack: pack, child: child!),
            ),
          ),
        );
      },
    );
  }
}
