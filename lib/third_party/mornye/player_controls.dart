// From Mornye (lib/widgets/player_playback_controls.dart,
// lib/widgets/player_volume_control.dart, lib/screens/now_playing_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the state is passed in; only the phone's own volume is set.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/tr.dart';
import 'loud_volume_guard.dart';
import 'material/look_icon.dart';
import 'playback_button.dart';
import 'player_slider.dart';

/// Previous, play or pause, and next.
class MornyeTransport extends StatelessWidget {
  const MornyeTransport({
    super.key,
    required this.playing,
    required this.loading,
    required this.onPrevious,
    required this.onPlayPause,
    required this.onNext,
  });

  final bool playing;
  final bool loading;
  final VoidCallback onPrevious;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    // The play and pause glyphs differ in weight; each keeps the same room.
    final play = playing ? 60.0 : 54.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Row(
        // As on any player: back is on the left in every language.
        textDirection: TextDirection.ltr,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          MornyePlaybackButton(
            icon: CupertinoIcons.backward_fill,
            tooltip: tr('Previous'),
            color: Colors.white,
            onPressed: onPrevious,
          ),
          MornyePlaybackButton(
            icon: playing
                ? CupertinoIcons.pause_fill
                : CupertinoIcons.play_fill,
            tooltip: playing ? tr('Pause') : tr('Play'),
            color: Colors.white,
            iconSize: play,
            padding: EdgeInsets.all((68 - play) / 2),
            loading: loading,
            onPressed: onPlayPause,
          ),
          MornyePlaybackButton(
            icon: CupertinoIcons.forward_fill,
            tooltip: tr('Next'),
            color: Colors.white,
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

/// The volume between two speakers. While it is being set the slider shows
/// where the finger is, and only the newest value waits for the phone.
class MornyeVolumeRow extends StatefulWidget {
  const MornyeVolumeRow({
    super.key,
    required this.volume,
    required this.onChanged,
    this.label,
    this.loudFrom,
    this.confirmLoud,
  });

  /// From 0 to 1, or null while it isn't known.
  final double? volume;
  final Future<void> Function(double volume) onChanged;
  final String? label;

  /// Going over this from below asks [confirmLoud] first; null never asks.
  final double? loudFrom;
  final Future<bool> Function()? confirmLoud;

  @override
  State<MornyeVolumeRow> createState() => _MornyeVolumeRowState();
}

class _MornyeVolumeRowState extends State<MornyeVolumeRow> {
  double? _preview;
  double? _pending;
  bool _dragging = false;
  bool _writing = false;
  final _loud = LoudVolumeGuard();

  /// Sets [value] as far as it may go without asking.
  void _request(double value) {
    final step = _loud.request(
      from: _preview ?? widget.volume ?? value,
      to: value,
      level: widget.loudFrom,
    );
    _set(step.value);
    if (step.ask) unawaited(_confirm());
  }

  Future<void> _confirm() async {
    final confirmed = await widget.confirmLoud?.call() ?? true;
    final target = _loud.answer(confirmed: confirmed);
    if (target != null && mounted) _set(target);
  }

  void _set(double value) {
    setState(() => _preview = value);
    _pending = value;
    if (!_writing) unawaited(_write());
  }

  Future<void> _write() async {
    _writing = true;
    try {
      while (_pending != null) {
        final value = _pending!;
        _pending = null;
        await widget.onChanged(value);
      }
    } finally {
      _writing = false;
      if (mounted && !_dragging) setState(() => _preview = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final known = widget.volume != null;
    final value = (_preview ?? widget.volume ?? 0).clamp(0.0, 1.0);
    final faint = Colors.white.withValues(alpha: 0.54);
    return IgnorePointer(
      ignoring: !known,
      child: Opacity(
        opacity: known ? 1 : 0.4,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Row(
            children: [
              LookIcon(CupertinoIcons.speaker_fill, size: 16, color: faint),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  label: widget.label ?? tr('Volume'),
                  child: MornyePlayerSlider(
                    value: value,
                    activeColor: Colors.white.withValues(alpha: 0.70),
                    inactiveColor: Colors.white.withValues(alpha: 0.12),
                    onChangeStart: (_) {
                      _dragging = true;
                      _loud.startGesture();
                    },
                    onChanged: _request,
                    onChangeEnd: (value) {
                      _dragging = false;
                      // While asking, the guard already holds the finger's.
                      if (!_loud.asking) _request(value);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 10),
              LookIcon(CupertinoIcons.speaker_3_fill, size: 16, color: faint),
            ],
          ),
        ),
      ),
    );
  }
}

/// A bare icon along the player's foot. The page it has open fills it.
class MornyeFooterButton extends StatelessWidget {
  const MornyeFooterButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    isSelected: selected,
    style: IconButton.styleFrom(
      minimumSize: const Size.square(48),
      foregroundColor: Colors.white,
      disabledForegroundColor: Colors.white38,
      backgroundColor: Colors.white.withValues(alpha: selected ? 0.16 : 0),
    ),
    icon: LookIcon(icon, size: 24),
    onPressed: onPressed,
  );
}
