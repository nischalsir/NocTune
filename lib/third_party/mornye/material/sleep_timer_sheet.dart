// From Mornye (lib/widgets/sleep_timer/sleep_timer_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../features/playback/player_host.dart';
import 'material_layer.dart';
import 'material_popups.dart';
import 'sleep_flower.dart';
import 'sleep_timer_choices.dart';
import 'sleep_timer_pill.dart';
import 'sleep_timer_reading.dart';

/// The sleep timer of the Material style on phones and tablets: a flower
/// with a petal for every five minutes. It closes by itself after a choice,
/// and the flower flies to the player's [SleepTimerPill].
Future<void> showSleepFlowerSheet(
  BuildContext context,
  MusicPlayerController controller,
  ColorScheme colorScheme, {
  required bool offersItemEnd,
}) async {
  String? chosen;
  SleepTimerPill.sheetOpen = true;
  await showMaterialSheet<void>(
    context,
    backgroundColor: colorScheme.surfaceContainerLow,
    builder: (context) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MaterialSheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Text(
              tr('Sleep timer'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Flexible(
            child: _SleepFlowerSheet(
              controller: controller,
              offersItemEnd: offersItemEnd,
              onChosen: (text) => chosen = text,
            ),
          ),
        ],
      ),
    ),
  );
  SleepTimerPill.sheetOpen = false;
  // The pill says it where there is one.
  final text = chosen;
  if (text != null && context.mounted && !SleepTimerPill.hasSlot) {
    showPlayerMessage(context, text);
  }
}

class _SleepFlowerSheet extends ConsumerStatefulWidget {
  const _SleepFlowerSheet({
    required this.controller,
    required this.offersItemEnd,
    required this.onChosen,
  });

  final MusicPlayerController controller;
  final bool offersItemEnd;

  /// Hears each choice in words.
  final ValueChanged<String> onChosen;

  @override
  ConsumerState<_SleepFlowerSheet> createState() => _SleepFlowerSheetState();
}

class _SleepFlowerSheetState extends ConsumerState<_SleepFlowerSheet> {
  final _dial = GlobalKey();
  Timer? _closing;
  int _bumps = 0;
  double _radius = 0;

  // The finger that turns the flower: where it is, and the minutes under it.
  int? _finger;
  double _angle = 0;
  double _reached = 0;
  int? _turned;

  MusicPlayerController get _player => widget.controller;

  SleepTimerReading get _reading => SleepTimerReading(
    _player,
    turned: _turned,
    rest: ref.read(playerSleepRestProvider),
  );

  @override
  void dispose() {
    _closing?.cancel();
    super.dispose();
  }

  String _line(BuildContext context) {
    return _reading.stopsAt(context) ??
        switch (_player.sleepTimerMode) {
          SleepTimerMode.endOfItem => playerSleepItemEndSet,
          _ => tr('Turn the flower, or pick a time'),
        };
  }

  // ---- choices

  void _closeAfter(double seconds) {
    _closing?.cancel();
    _closing = Timer(
      MotionPace.duration(Duration(milliseconds: (seconds * 1000).round())),
      () {
        if (mounted &&
            (ModalRoute.of(context)?.isCurrent ?? false)) {
          Navigator.of(context).pop();
        }
      },
    );
  }

  void _setMinutes(int minutes) {
    _player.setSleepTimer(Duration(minutes: minutes));
    widget.onChosen(
      tr('Sleep timer set for {duration}', {'duration': tr('{minutes, plural, =1{1 minute} other{{minutes} minutes}}', {'minutes': minutes})}),
    );
  }

  void _choose(VoidCallback set, String text, {double stays = 1.25}) {
    HapticFeedback.selectionClick();
    set();
    widget.onChosen(text);
    setState(() => _bumps++);
    _closeAfter(stays);
  }

  void _pick(int minutes) {
    HapticFeedback.selectionClick();
    _setMinutes(minutes);
    setState(() => _bumps++);
    _closeAfter(1.25);
  }

  /// A step by a screen reader. The sheet stays for the next one.
  void _stepTo(int minutes) {
    _closing?.cancel();
    HapticFeedback.selectionClick();
    _setMinutes(minutes);
    setState(() => _bumps++);
  }

  // ---- turning the flower

  void _fingerDown(PointerDownEvent event) {
    if (_finger != null) return;
    _closing?.cancel();
    _finger = event.pointer;
    _angle = SleepFlower.angleAt(event.localPosition, _radius);
    final minutes = _angle / (2 * math.pi) * 60;
    // Past an hour a touch means the second row.
    _reached = (_reading.minutesLeft ?? 0) > 60 ? minutes + 60 : minutes;
    _turnTo(_reached);
  }

  void _fingerMove(PointerMoveEvent event) {
    if (event.pointer != _finger) return;
    final angle = SleepFlower.angleAt(event.localPosition, _radius);
    _reached = (_reached + SleepFlower.turn(_angle, angle) / (2 * math.pi) * 60)
        .clamp(1.0, sleepFlowerMaxMinutes.toDouble());
    _angle = angle;
    _turnTo(_reached);
  }

  void _turnTo(double reached) {
    final minutes = ((reached / 5 - .25).ceil() * 5).clamp(
      5,
      sleepFlowerMaxMinutes,
    );
    if (minutes == _turned) return;
    HapticFeedback.selectionClick();
    setState(() {
      _turned = minutes;
      _bumps++;
    });
  }

  void _fingerUp(PointerEvent event) {
    if (event.pointer != _finger) return;
    _finger = null;
    final minutes = _turned;
    if (event is PointerUpEvent && minutes != null) {
      _setMinutes(minutes);
      _closeAfter(1.35);
    }
    setState(() => _turned = null);
  }

  // ---- closing

  void _leave() {
    _closing?.cancel();
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    final box = _dial.currentContext?.findRenderObject();
    if (SleepTimerPill.takeFlower(
      context,
      overlay: overlay,
      flower: box,
      reading: _reading,
      rim: _surface(context),
    )) {
      setState(() => _flown = true);
    }
  }

  /// The flower is on its way and leaves its place here empty.
  bool _flown = false;

  // ---- the sheet

  /// The sheet's own colour, as [showSleepFlowerSheet] picks it.
  Color _surface(BuildContext context) {
    return Theme.of(context).colorScheme.surfaceContainerLow;
  }

  @override
  Widget build(BuildContext context) {
    // The player's own values are read; these say when they change.
    ref
      ..watch(playerSleepModeProvider)
      ..watch(playerSleepLeftProvider)
      ..watch(playerSleepRestProvider);
    final screen = MediaQuery.sizeOf(context);
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped && !_flown) _leave();
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final low = screen.width > screen.height && box.maxHeight < 420;
          if (low && box.maxWidth >= 460) {
            final side = math.min(box.maxHeight - 12, box.maxWidth * .42);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  _flower(context, side.clamp(140.0, 320.0)),
                  const SizedBox(width: 20),
                  Expanded(
                    child: SingleChildScrollView(child: _controls(context)),
                  ),
                ],
              ),
            );
          }
          final side = math.min(
            box.maxWidth - 32,
            box.maxHeight - 210 * math.max(1, scale * .9),
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: _flower(context, side.clamp(200.0, 336.0))),
                const SizedBox(height: 10),
                _controls(context),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _flower(BuildContext context, double side) {
    _radius = SleepFlower.radiusFor(side);
    final reading = _reading;
    final words = reading.words;
    return SleepFlowerSemantics(
      reading: reading,
      line: _line(context),
      onStep: _stepTo,
      child: Opacity(
        opacity: _flown ? 0 : 1,
        child: Listener(
          onPointerDown: _fingerDown,
          onPointerMove: _fingerMove,
          onPointerUp: _fingerUp,
          onPointerCancel: _fingerUp,
          // A finger on a petal turns the flower and never drags the sheet.
          child: RawGestureDetector(
            key: _dial,
            gestures: {
              EagerGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    EagerGestureRecognizer.new,
                    (_) {},
                  ),
            },
            child: SleepFlower(
              key: const ValueKey('sleep-flower'),
              minutes: reading.petals,
              radius: _radius,
              rim: _surface(context),
              number: words.number,
              unit: words.unit,
              bumps: _bumps,
              unfolds: true,
              touchable: true,
            ),
          ),
        ),
      ),
    );
  }

  /// The line and the choices.
  Widget _controls(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SleepTimerLine(_line(context)),
        const SizedBox(height: 14),
        SleepTimerChoices(
          mode: _player.sleepTimerMode,
          turning: _turned != null,
          minutes: _turned ?? _reading.minutesLeft,
          offersItemEnd: widget.offersItemEnd,
          onMinutes: _pick,
          onItemEnd: () => _choose(
            _player.setSleepTimerEndOfSong,
            playerSleepItemEndSet,
            stays: 1.5,
          ),
          onOff: () => _choose(
            _player.cancelSleepTimer,
            tr('Sleep timer turned off'),
            stays: .75,
          ),
        ),
      ],
    );
  }
}
