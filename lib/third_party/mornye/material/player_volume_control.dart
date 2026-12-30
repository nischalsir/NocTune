// From Mornye (lib/widgets/player_volume_control.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// it sets this phone's volume or NocTune's own fine one, and only draws the
// Material slider.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../features/playback/system_volume.dart';
import '../../../features/settings/settings_actions.dart';
import '../../../features/settings/settings_controller.dart';
import '../loud_volume_guard.dart';
import 'glyph_swap.dart';
import 'material_layer.dart';
import 'material_slider.dart';

/// The volume slider of the Material player, between volume icons.
class PlayerVolumeControl extends ConsumerStatefulWidget {
  const PlayerVolumeControl({super.key});

  @override
  ConsumerState<PlayerVolumeControl> createState() =>
      _PlayerVolumeControlState();
}

class _PlayerVolumeControlState extends ConsumerState<PlayerVolumeControl> {
  double? _preview;
  double? _pendingVolume;
  bool _dragging = false;
  bool _writing = false;
  final _loud = LoudVolumeGuard();

  /// The volume the platform last reported, kept by [build].
  double? _volume;

  void _startGesture() {
    _dragging = true;
    _loud.startGesture();
  }

  /// With Confirm loud volume on, a move past the level stops there and
  /// asks. Volume buttons never come through here.
  void _request(double value) {
    if (ref.read(fineVolumeProvider) != null) {
      value = (value * 100).round() / 100;
    }
    final settings = ref.read(settingsProvider);
    final level = settings.confirmLoudVolume
        ? settings.loudVolumeLevel / 100
        : null;
    final step = _loud.request(
      from: _preview ?? _volume ?? value,
      to: value,
      level: level,
    );
    _setVolume(step.value);
    if (step.ask) unawaited(_confirmLoud(level!));
  }

  /// The end of a touch repeats a value the bar already had. While asking,
  /// the guard already holds the finger's.
  void _end(double value) {
    if (!_loud.asking) _request(value);
  }

  Future<void> _confirmLoud(double level) async {
    final confirmed = await confirmLoudVolume(context, level);
    final target = _loud.answer(confirmed: confirmed);
    if (target != null && mounted) _setVolume(target);
  }

  void _setVolume(double value) {
    setState(() => _preview = value);
    _pendingVolume = value;
    if (!_writing) unawaited(_flushVolume());
  }

  Future<void> _flushVolume() async {
    _writing = true;
    try {
      // Send changes during the gesture. If the platform is still processing
      // a write, keep only the newest value instead of queuing stale positions.
      while (mounted && _pendingVolume != null) {
        final value = _pendingVolume!;
        _pendingVolume = null;
        await (ref.read(fineVolumeProvider) == null
            ? setSystemVolume(value)
            : ref.read(fineVolumeProvider.notifier).set((value * 100).round()));
      }
    } finally {
      _writing = false;
      if (mounted && !_dragging) setState(() => _preview = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fine = ref.watch(fineVolumeProvider);
    final system = ref.watch(systemVolumeProvider).value;
    final volume = fine == null ? system : fine / 100;
    _volume = volume;
    final value = (_preview ?? volume ?? 0).clamp(0.0, 1.0);
    final delta = fine != null ? 0.01 : 0.05;
    String percentage(double volume) => '${(volume * 100).round()}%';
    VoidCallback? by(double change) => volume == null
        ? null
        : () {
            _loud.startGesture();
            _request((value + change).clamp(0, 1));
          };
    return Semantics(
      label: fine == null ? tr('Volume') : tr('Fine player volume'),
      slider: true,
      enabled: volume != null,
      excludeSemantics: true,
      value: volume == null ? null : percentage(value),
      increasedValue: volume == null
          ? null
          : percentage((value + delta).clamp(0, 1)),
      decreasedValue: volume == null
          ? null
          : percentage((value - delta).clamp(0, 1)),
      onIncrease: by(delta),
      onDecrease: by(-delta),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: _slider(value, enabled: volume != null),
      ),
    );
  }

  /// The expressive slider has no drag-start callback, so the pointer marks
  /// the drag that keeps system-volume echoes from resetting the thumb.
  Widget _slider(double value, {required bool enabled}) {
    final colors = Theme.of(context).colorScheme;
    void release() {
      if (!_dragging) return;
      _dragging = false;
      if (!_writing && mounted) setState(() => _preview = null);
    }

    return Row(
      children: [
        // The speaker pops to muted and back as the level reaches zero.
        GlyphSwap(
          value: value <= 0,
          child: AppIcon(
            value <= 0 ? Icons.volume_mute_rounded : Icons.volume_down_rounded,
            size: 20,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: IgnorePointer(
            ignoring: !enabled,
            child: Opacity(
              opacity: enabled ? 1 : 0.4,
              child: Listener(
                onPointerDown: (_) => _startGesture(),
                onPointerUp: (_) => release(),
                onPointerCancel: (_) => release(),
                child: MaterialSlider(
                  // As thin as the seek bar above it, with a shorter handle,
                  // so volume stays secondary to it.
                  trackThickness: 4,
                  thumbLength: 20,
                  value: value,
                  label: '${(value * 100).round()}%',
                  onChanged: enabled ? _request : null,
                  onChangeEnd: _end,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        AppIcon(
          Icons.volume_up_rounded,
          size: 20,
          color: colors.onSurfaceVariant,
        ),
      ],
    );
  }
}
