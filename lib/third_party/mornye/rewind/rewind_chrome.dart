// From Mornye (lib/screens/listening_rewind/rewind_chrome.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in the folder above. Changed for NocTune:
// only the phone row, with its glass look.

import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../material/look_icon.dart';
import 'rewind_words.dart';
import 'rewind_music.dart';

/// Over the pages of a story: how far it is, the song behind it, its sound
/// and Close.
class RewindTopRow extends StatelessWidget {
  const RewindTopRow({
    super.key,
    required this.color,
    this.progress,
    this.music,
    this.onMusic,
  });

  final Color color;
  final Widget? progress;
  final RewindMusic? music;
  final VoidCallback? onMusic;

  /// The room the row takes under the window's own padding.
  static const height = 52.0;

  static const _height = 48.0;

  /// Turns the music on and off; away while the story has none.
  Widget? _sound() {
    final music = this.music;
    if (music == null) return null;
    return ListenableBuilder(
      listenable: music,
      builder: (context, _) {
        if (!music.available) return const SizedBox.shrink();
        final on = music.on;
        return IconButton(
          tooltip: on
              ? rewindTexts.listeningRewindMusicOff
              : rewindTexts.listeningRewindMusicOn,
          icon: LookIcon(
            on ? CupertinoIcons.speaker_2 : CupertinoIcons.speaker_slash,
            color: color,
          ),
          onPressed: onMusic,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: _height,
              child: Stack(
                children: [
                  Center(child: progress),
                  // The bars stay where they are when a song comes or goes.
                  if (music case final music?)
                    Positioned(
                      top: _height / 2 + 6,
                      left: 0,
                      right: 0,
                      child: _SongLine(music: music, color: color),
                    ),
                ],
              ),
            ),
          ),
          ?_sound(),
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: LookIcon(CupertinoIcons.xmark, color: color),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    ),
  );
}

/// The song behind the page, small under the bars. A page about an artist or
/// an album does not name the one it plays.
class _SongLine extends StatelessWidget {
  const _SongLine({required this.music, required this.color});

  final RewindMusic music;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final ink = color.withValues(alpha: .8);
    return ListenableBuilder(
      listenable: music,
      builder: (context, _) => AnimatedSwitcher(
        duration: still ? Duration.zero : const Duration(milliseconds: 500),
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [...previous, ?current],
        ),
        child: switch (music.song) {
          final song? => Row(
            key: ValueKey(song.id),
            children: [
              LookIcon(CupertinoIcons.music_note, size: 13, color: ink),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '${song.title} · ${song.displayArtist}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.2),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 12, height: 1.2, color: ink),
                ),
              ),
            ],
          ),
          null => const SizedBox.shrink(),
        },
      ),
    );
  }
}

/// A bar for every page: the ones told are full, the one on screen fills.
class RewindProgress extends StatelessWidget {
  const RewindProgress({
    super.key,
    required this.count,
    required this.index,
    required this.value,
    required this.color,
    this.thickness = 4,
  });

  final int count;
  final int index;

  /// How much of the page on screen has been told, 0 to 1.
  final ValueListenable<double> value;
  final Color color;
  final double thickness;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, thickness),
        painter: _ProgressPainter(
          this,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    ),
  );
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter(this.bar, {required this.rtl}) : super(repaint: bar.value);

  final RewindProgress bar;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 4.0;
    final count = bar.count;
    final wide = (size.width - gap * (count - 1)) / count;
    if (wide <= 0) return;
    final radius = Radius.circular(size.height / 2);
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final from = i * (wide + gap);
      void fill(double width, double opacity) {
        if (width <= 0) return;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              rtl ? size.width - from - width : from,
              0,
              width,
              size.height,
            ),
            radius,
          ),
          paint..color = bar.color.withValues(alpha: opacity),
        );
      }

      fill(wide, .28);
      final told = i < bar.index
          ? 1.0
          : i == bar.index
          ? bar.value.value.clamp(0.0, 1.0)
          : 0.0;
      fill(told <= 0 ? 0 : math.max(size.height, wide * told), 1);
    }
  }

  @override
  bool shouldRepaint(_ProgressPainter oldDelegate) =>
      bar.count != oldDelegate.bar.count ||
      bar.index != oldDelegate.bar.index ||
      bar.color != oldDelegate.bar.color ||
      bar.value != oldDelegate.bar.value ||
      rtl != oldDelegate.rtl;
}
