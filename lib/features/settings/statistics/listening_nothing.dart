// From Mornye (lib/screens/listening_statistics/listening_nothing.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart' hide playbackPositionProvider;
import '../../../core/tr.dart';
import '../../../third_party/mornye/material/expressive_button.dart';
import '../../playback/queue_menu.dart' show shuffleLibraryQueue;
import '../settings_controller.dart';
import 'listening_bars.dart';

/// The listening statistics before the first song: soft bars, and a way to
/// play one, or to record again where that is off.
class ListeningNothing extends ConsumerStatefulWidget {
  const ListeningNothing({
    super.key,
    required this.today,
    required this.recording,
    required this.plotHeight,
    required this.onLook,
    this.maxWidth = double.infinity,
    this.maxBarWidth = 72,
    this.edge = 24,
  });

  final DateTime today;
  final bool recording;
  final double plotHeight;

  /// Reads the record again, while the first song is on its way into it.
  final VoidCallback onLook;

  /// The widest the bars stand.
  final double maxWidth;

  /// As in [ListeningGhostBars].
  final double maxBarWidth;
  final double edge;

  @override
  ConsumerState<ListeningNothing> createState() => _ListeningNothingState();
}

class _ListeningNothingState extends ConsumerState<ListeningNothing> {
  Timer? _firstSong;

  @override
  void dispose() {
    _firstSong?.cancel();
    super.dispose();
  }

  Future<void> _shuffle() async {
    await shuffleLibraryQueue(context, ref);
    if (!mounted) return;
    _firstSong?.cancel();
    _firstSong = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (timer.tick > 15) return timer.cancel();
      widget.onLook();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recording = widget.recording;
    final hasSongs =
        (ref.watch(libraryStatsProvider).value?.trackCount ?? 0) > 0;
    return Column(
      children: [
        const SizedBox(height: 24),
        Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.maxWidth),
            child: ListeningGhostBars(
              today: widget.today,
              plotHeight: widget.plotHeight,
              maxBarWidth: widget.maxBarWidth,
              edge: widget.edge,
            ),
          ),
        ),
        const SizedBox(height: 28),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.edge),
          child: Column(
            children: [
              Text(
                recording ? tr('Nothing played yet') : tr('Recording is off'),
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  recording
                      ? tr('Play a song and today gets its first bar.')
                      : tr(
                          'Turn it on and what you play from now on shows up here.',
                        ),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (!recording || hasSongs) ...[
                const SizedBox(height: 20),
                ExpressiveButton(
                  onPressed: recording
                      ? _shuffle
                      : () => ref
                            .read(settingsProvider.notifier)
                            .setRecordListening(true),
                  icon: Icon(
                    recording ? Icons.shuffle : Icons.insights_outlined,
                  ),
                  child: Text(
                    recording ? tr('Shuffle library') : tr('Turn on recording'),
                  ),
                ),
              ],
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }
}
