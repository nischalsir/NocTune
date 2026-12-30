// From Mornye (lib/widgets/player_length_clock.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kept_options.dart';
import '../../../core/tr.dart';
import 'slider_hold.dart';
import 'step_swap.dart';

/// The song's length at the end of the Material player's line. A tap counts
/// down what is left instead, and the player keeps the choice.
class PlayerLengthClock extends ConsumerStatefulWidget {
  /// Whether the time left shows in place of the length.
  static const timeLeft = KeptOption('player_time_left', false);

  const PlayerLengthClock({
    super.key,
    required this.seconds,
    required this.length,
    required this.format,
    required this.style,
    required this.scrubbing,
  });

  final int seconds;
  final int length;
  final String Function(num seconds) format;
  final TextStyle? style;
  final bool scrubbing;

  @override
  ConsumerState<PlayerLengthClock> createState() => _PlayerLengthClockState();
}

class _PlayerLengthClockState extends ConsumerState<PlayerLengthClock> {
  late bool _left = ref
      .read(keptOptionsProvider)
      .of(PlayerLengthClock.timeLeft);

  /// Kept while its text stays, as the length does all song long.
  ScrubTime? _shown;

  void _turn() {
    HapticFeedback.selectionClick();
    setState(() => _left = !_left);
    ref
        .read(keptOptionsProvider.notifier)
        .set(PlayerLengthClock.timeLeft, _left);
  }

  ScrubTime _time(String text) {
    final shown = _shown;
    if (shown != null &&
        shown.text == text &&
        shown.style == widget.style &&
        shown.scrubbing == widget.scrubbing) {
      return shown;
    }
    return _shown = ScrubTime(
      text,
      style: widget.style,
      scrubbing: widget.scrubbing,
      alignment: Alignment.centerRight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.format(
      (widget.length - widget.seconds).clamp(0, widget.length),
    );
    final clock = StepSwap(
      value: _left,
      step: _left ? 1 : -1,
      distance: 10,
      alignment: Alignment.centerRight,
      // U+2212, the minus that is as wide as a digit.
      child: _time(_left ? '\u2212$left' : widget.format(widget.length)),
    );
    // Keep the seek track in place when the player learns the duration.
    // Only turn the clock into a button once there is time to count down.
    final area = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 32),
      child: Align(
        alignment: Alignment.centerRight,
        widthFactor: 1,
        heightFactor: 1,
        child: clock,
      ),
    );
    if (widget.length <= 0) return area;
    return Semantics(
      button: true,
      label: _left ? tr('{time} left', {'time': left}) : null,
      excludeSemantics: _left,
      onTap: _turn,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _turn,
          excludeFromSemantics: true,
          child: area,
        ),
      ),
    );
  }
}
