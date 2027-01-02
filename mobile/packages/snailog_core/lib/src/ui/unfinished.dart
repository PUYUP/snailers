import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/storage/preferences.dart';
import '../i18n/tr.dart';
import 'say.dart';

/// What was being filled in when the phone closed the app. Android does that to make room, for
/// the camera or for a message somebody only wanted to read. A form writes it down as the app
/// leaves the screen ([KeepsUnfinished]); once it's saved or left, it's gone.
///
/// A form is known by the way to it, so it can be opened again; one that is part of a page has
/// a name that isn't a way.
class Unfinished {
  Unfinished(this._preferences);

  final SharedPreferences? _preferences;

  static const _key = 'unfinished';

  /// After that nobody knows any more what it was about.
  static const _lasts = Duration(days: 7);

  /// Until then they were in the middle of it.
  static const _justNow = Duration(hours: 12);

  Map<String, Map<String, Object?>> get _all {
    final text = _preferences?.getString(_key);
    if (text == null) return {};
    try {
      return {
        for (final MapEntry(:key, :value) in (jsonDecode(text) as Map<String, Object?>).entries)
          if (value case final Map<String, Object?> kept when _age(kept) < _lasts) key: kept,
      };
    } on Object catch (error) {
      debugPrint('unfinished: can’t be read: $error');
      return {};
    }
  }

  set _all(Map<String, Map<String, Object?>> all) => unawaited(
    all.isEmpty ? _preferences?.remove(_key) : _preferences?.setString(_key, jsonEncode(all)),
  );

  static Duration _age(Map<String, Object?> kept) => DateTime.now().difference(_at(kept)).abs();

  static DateTime _at(Map<String, Object?> kept) => DateTime.parse(kept['at']! as String);

  void keep(String form, Map<String, Object?> filled) {
    if (_preferences == null) return;
    try {
      _all = {
        ..._all,
        form: {'at': DateTime.now().toIso8601String(), 'filled': filled},
      };
    } on Object catch (error) {
      debugPrint('unfinished: can’t be kept: $error');
    }
  }

  /// For once: should it be what closed the app, it won't do that again.
  Map<String, Object?>? take(String form) {
    final kept = _all[form];
    if (kept == null) return null;
    forget(form);
    return kept['filled'] as Map<String, Object?>?;
  }

  void forget(String form) => _all = _all..remove(form);

  /// They signed out: the next one here has nothing to do with it.
  void forgetAll() => _all = {};

  bool _told = false;

  /// The way to the form to go on with as the app opens. Each of them once.
  String? goOnWith() {
    if (_told) return null;
    _told = true;
    final all = _all;
    final ways = [
      for (final MapEntry(key: way, value: kept) in all.entries)
        if (way.startsWith('/') && kept['told'] != true && _age(kept) < _justNow) way,
    ]..sort((a, b) => _at(all[b]!).compareTo(_at(all[a]!)));
    final way = ways.firstOrNull;
    if (way == null) return null;
    _all = {
      ...all,
      way: {...all[way]!, 'told': true},
    };
    return way;
  }
}

final unfinishedProvider = Provider<Unfinished>(
  (ref) => Unfinished(ref.watch(preferencesProvider)),
);

/// A form in which what was filled in is still there when the phone closed the app meanwhile.
mixin KeepsUnfinished<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  late final Unfinished _unfinished;
  late final AppLifecycleListener _leaves;
  bool _kept = false;

  /// Which form this is (see [Unfinished]).
  String get form;

  /// What's in it now; null when there's nothing to lose.
  Map<String, Object?>? get filledIn;

  /// Puts it back as it was. Says whether that is something to tell them about.
  bool fillIn(Map<String, Object?> filled);

  @override
  void initState() {
    super.initState();
    _unfinished = ref.read(unfinishedProvider);
    _leaves = AppLifecycleListener(onHide: _keep);
    final filled = _unfinished.take(form);
    if (filled == null) return;
    var tells = false;
    try {
      tells = fillIn(filled);
    } on Object catch (error) {
      debugPrint('unfinished: $form: $error');
    }
    if (!tells) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) say(context, tr('What you filled in is still here.'));
    });
  }

  void _keep() {
    final filled = filledIn;
    if (filled != null) {
      _kept = true;
      _unfinished.keep(form, filled);
    } else if (_kept) {
      forgetIt();
    }
  }

  /// Something is done that must not be done twice, and what's written down doesn't know it.
  void keepAgain() {
    if (_kept) _keep();
  }

  void forgetIt() {
    _kept = false;
    _unfinished.forget(form);
  }

  @override
  void dispose() {
    _leaves.dispose();
    if (_kept) forgetIt();
    super.dispose();
  }
}

/// Opens the form they were in the middle of, as soon as the app is there again.
class GoesOn extends ConsumerStatefulWidget {
  const GoesOn({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<GoesOn> createState() => _GoesOnState();
}

class _GoesOnState extends ConsumerState<GoesOn> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Someone who came by a link, or is being told what's new, is reading something else.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      if (ref.read(unfinishedProvider).goOnWith() case final way?) unawaited(context.push(way));
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
