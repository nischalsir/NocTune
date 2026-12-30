// From Mornye (lib/lock_screen_main.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE and COPYING. Changed for NocTune:
// the app's own languages, and no moving covers.

/// The page over Android's lock screen. It runs in an engine of its own that
/// starts and ends with the page, so it reads no settings and no files of the
/// app: everything it shows comes from the app's engine, through the activity.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/tr.dart';
import 'lock_player_look.dart';
import 'lock_player_state.dart';
import 'lock_player_view.dart';

/// Called by `lockScreenMain` in `main.dart`.
void runLockScreen() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  // The page is told everything by the app's engine and reads no provider.
  runApp(const LockScreenApp());
}

class LockScreenApp extends StatefulWidget {
  const LockScreenApp({
    super.key,
    this.channel = const MethodChannel('noctune/lock_page'),
  });

  final MethodChannel channel;

  @override
  State<LockScreenApp> createState() => _LockScreenAppState();
}

class _LockScreenAppState extends State<LockScreenApp>
    with WidgetsBindingObserver {
  final _view = GlobalKey<LockPlayerViewState>();
  Map<Object?, Object?> _look = const {};
  LockPlayerState _state = const LockPlayerState();
  LockPlayerLyrics _lyrics = LockPlayerLyrics.none;
  bool _awake = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.channel.setMethodCallHandler(_called);
    unawaited(_ask('ready'));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.channel.setMethodCallHandler(null);
    super.dispose();
  }

  // The phone's theme can change under the page.
  @override
  void didChangePlatformBrightness() => setState(() {});

  /// The back gesture steps aside, as pulling the page down does.
  @override
  Future<bool> didPopRoute() async {
    await _ask('aside');
    return true;
  }

  Future<Object?> _called(MethodCall call) async {
    final value = call.arguments;
    switch (call.method) {
      case 'settle':
        _view.currentState?.settle();
      case 'show' when value is Map:
        setState(() {
          for (final MapEntry(:key, :value) in value.entries) {
            _take(key, value);
          }
        });
    }
    return null;
  }

  void _take(Object? key, Object? value) {
    switch ((key, value)) {
      case ('look', final Map<Object?, Object?> look):
        _look = look;
        if (look['language'] case final String language) appLanguage = language;
      case ('state', final Map<Object?, Object?> state):
        _state = LockPlayerState.fromMap(state);
      case ('lyrics', final Map<Object?, Object?> lyrics):
        _lyrics = LockPlayerLyrics.fromMap(lyrics);
      case ('awake', final bool awake):
        _awake = awake;
    }
  }

  Future<void> _ask(String method, [Object? value]) async {
    try {
      await widget.channel.invokeMethod<void>(method, value);
    } on MissingPluginException {
      // The page is on its way out.
    } on PlatformException {
      // Nothing to do about it here.
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = WidgetsBinding.instance.platformDispatcher;
    final light = switch (_look['theme']) {
      'light' => true,
      'dark' => false,
      _ => platform.platformBrightness == Brightness.light,
    };
    final look = LockPlayerLook.fromJson(Map<String, dynamic>.from(_look));
    return ColoredBox(
      color: const Color(0xff000000),
      child: _state.song == null
          ? const SizedBox.expand()
          : Directionality(
              textDirection: TextDirection.ltr,
              child: LockPlayerView(
                key: _view,
                state: _state,
                lyrics: _lyrics,
                style: look.style,
                swipeSkips: look.swipeSkips,
                light: light,
                awake: _awake,
                calm: _look['calm'] == true,
                date: DateFormat.MMMMEEEEd(dateLanguage).format,
                onCommand: (command, [value = 0]) => unawaited(
                  _ask('command', {'name': command.name, 'value': value}),
                ),
                onUnlock: () => unawaited(_ask('unlock')),
                onAside: () => unawaited(_ask('aside')),
              ),
            ),
    );
  }
}
