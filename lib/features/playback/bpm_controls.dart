// From Mornye (lib/widgets/playback_bpm_controls.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// only the phone's glass look, on NocTune's providers.

import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/beat_taps.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/spotiflac/mornye_theme.dart';
import 'playback_options.dart';
import 'song_bpm.dart';

/// Reads the time of a tap; a test sets its own.
@visibleForTesting
Duration Function()? debugBeatTapClock;

/// The playing song's tempo in beats a minute, typed or stepped. It sets the
/// speed that brings the song there: [onSpeed] saves it.
///
/// Under it the listener taps along, halves or doubles the song's own tempo
/// where the measured one is wrong. That changes no speed.
class BpmControls extends ConsumerStatefulWidget {
  const BpmControls({super.key, required this.speed, required this.onSpeed});

  /// The speed the song plays at now.
  final double speed;
  final ValueChanged<double> onSpeed;

  @override
  ConsumerState<BpmControls> createState() => _BpmControlsState();
}

class _BpmControlsState extends ConsumerState<BpmControls> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  final _clock = Stopwatch()..start();
  final _taps = BeatTaps();

  /// A typed tempo was past what the speed allows.
  bool _pastRange = false;

  int? _bpm;
  int? get _target => switch (_bpm) {
    final bpm? => (bpm * widget.speed).round(),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void dispose() {
    _focus.dispose();
    _field.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      _field.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _field.text.length,
      );
    } else {
      _submit();
    }
  }

  /// Follows the speed, but never what is being typed.
  void _showTarget() {
    if (_focus.hasFocus) return;
    final text = _target?.toString() ?? '';
    if (_field.text != text) _field.text = text;
  }

  static int _slowest(int bpm) => (bpm * PlaybackTempo.minSpeed).ceil();
  static int _fastest(int bpm) => (bpm * PlaybackTempo.maxSpeed).floor();

  void _submit() {
    final typed = int.tryParse(_field.text);
    if (typed == null || typed == _target) {
      _showTarget();
      return;
    }
    _play(typed);
  }

  /// Plays the song at [target] beats a minute, or as near as it gets.
  void _play(int target) {
    final bpm = _bpm;
    if (bpm == null) return;
    final reached = target.clamp(_slowest(bpm), _fastest(bpm));
    setState(() => _pastRange = reached != target);
    widget.onSpeed(reached / bpm);
    // The speed may be the same as before, which rebuilds nothing.
    if (!_focus.hasFocus) _field.text = '$reached';
  }

  void _correct(double bpm) {
    final id = ref.read(playingBpmSongProvider);
    if (id == null) return;
    final settled = settledBpm(
      bpm,
      measured: ref.read(measuredBpmProvider).value,
    );
    if (settled < minSongBpm || settled > maxSongBpm) return;
    _pastRange = false;
    ref.read(songBpmsProvider.notifier).set(id, settled);
  }

  void _tap() {
    HapticFeedback.selectionClick();
    final tapped = _taps.add(debugBeatTapClock?.call() ?? _clock.elapsed);
    // The listener hears the song at its present speed.
    if (tapped != null) _correct(tapped / widget.speed);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playingBpmSongProvider, (_, _) {
      _taps.clear();
      _pastRange = false;
    });
    // Watched here too, as a tapped tempo settles on the measured one.
    ref.watch(measuredBpmProvider);
    final song = ref.watch(playingBpmProvider);
    // After a song change the last song's tempo stays in it a while.
    final bpm = _bpm = song.isLoading ? null : song.value;
    _showTarget();
    final target = _target;
    final tapping = _taps.count > 0 && _taps.count < BeatTaps.needed;
    final stopped =
        _pastRange &&
        bpm != null &&
        (target == _slowest(bpm) || target == _fastest(bpm));
    final status = stopped
        ? tr('This song can play from {slowest} to {fastest} BPM', {
            'slowest': _slowest(bpm),
            'fastest': _fastest(bpm),
          })
        : bpm != null
        ? tr('This song is {bpm} BPM', {'bpm': bpm})
        : song.isLoading
        ? tr('Listening for the beat…')
        : tr('No steady beat found. Tap along to set it.');
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Song tempo'), style: theme.textTheme.bodyLarge),
                    Text(
                      status,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              _step(
                CupertinoIcons.minus,
                tr('1 BPM slower'),
                bpm != null && target! > _slowest(bpm)
                    ? () => _play(_target! - 1)
                    : null,
              ),
              _number(context),
              _step(
                CupertinoIcons.plus,
                tr('1 BPM faster'),
                bpm != null && target! < _fastest(bpm)
                    ? () => _play(_target! + 1)
                    : null,
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: MornyeActionButton(
                  label: tapping ? tr('Keep tapping') : tr('Tap the beat'),
                  kind: MornyeActionKind.tonal,
                  onPressed: _tap,
                ),
              ),
              _share(
                '÷2',
                tr("Halve the song's BPM"),
                bpm != null && bpm / 2 >= minSongBpm
                    ? () => _correct(bpm / 2)
                    : null,
              ),
              _share(
                '×2',
                tr("Double the song's BPM"),
                bpm != null && bpm * 2 <= maxSongBpm
                    ? () => _correct(bpm * 2)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _step(IconData icon, String label, VoidCallback? onPressed) =>
      IconButton(
        tooltip: label,
        style: IconButton.styleFrom(
          backgroundColor: MornyeTheme.controlFill(context),
          minimumSize: const Size.square(44),
        ),
        iconSize: 18,
        onPressed: onPressed,
        icon: LookIcon(icon),
      );

  Widget _share(String label, String hint, VoidCallback? onPressed) => Tooltip(
    message: hint,
    child: TextButton(
      style: TextButton.styleFrom(minimumSize: const Size(52, 48)),
      onPressed: onPressed,
      child: Text(label, semanticsLabel: hint),
    ),
  );

  Widget _number(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: tr('Song tempo, BPM'),
      child: SizedBox(
        width: MediaQuery.textScalerOf(context).scale(60),
        child: CupertinoTextField(
          controller: _field,
          focusNode: _focus,
          enabled: _bpm != null,
          placeholder: '–',
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ],
          style: theme.textTheme.titleLarge?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(vertical: 8),
          onSubmitted: (_) => _focus.unfocus(),
          onTapOutside: (_) => _focus.unfocus(),
        ),
      ),
    );
  }
}
