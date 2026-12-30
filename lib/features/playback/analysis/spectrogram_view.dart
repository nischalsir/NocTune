// From Mornye (lib/widgets/audio_analysis_spectrogram.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// it is given the picture and saves nothing itself.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../../core/theme/noc_theme.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/action_button.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import 'spectrogram_colors.dart';

/// A spectrogram with its axes, on black in either theme.
class SpectrogramView extends StatelessWidget {
  final ui.Image image;
  final int sampleRate;
  final double maxFreq;
  final double duration;
  final int channels;
  final int selectedChannel;
  final bool channelLoading;
  final ValueChanged<int> onChannelChanged;

  /// Saves the plot as an image; null while a save or channel load runs.
  final VoidCallback? onSave;

  /// Whether the plot was just saved.
  final bool saved;

  const SpectrogramView({
    super.key,
    required this.image,
    required this.sampleRate,
    required this.maxFreq,
    required this.duration,
    required this.channels,
    required this.selectedChannel,
    required this.channelLoading,
    required this.onChannelChanged,
    required this.onSave,
    this.saved = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const labelColor = Color(0xFFB5B5B5);

    final card = Material(
      color: Colors.black,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: channels > 1
                      ? SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            spacing: 6,
                            children: [
                              for (var at = -1; at < channels; at++)
                                MornyeChoiceChip(
                                  label: at < 0 ? tr('Channels') : tr('Ch {at}', {'at': at + 1}),
                                  selected: selectedChannel == at,
                                  onSelected: channelLoading
                                      ? null
                                      : () => onChannelChanged(at),
                                ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                IconButton(
                  icon: LookIcon(
                    saved ? CupertinoIcons.checkmark : CupertinoIcons.arrow_down_circle,
                    size: 20,
                  ),
                  tooltip: saved ? tr('Spectrogram saved') : tr('Save Spectrogram'),
                  color: labelColor,
                  onPressed: onSave,
                ),
              ],
            ),
          ),
          if (channelLoading)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const leftGutter = 34.0;
                const bottomGutter = 18.0;
                final plotWidth = constraints.maxWidth - leftGutter;
                final plotHeight = plotWidth / 2.0;
                final totalHeight = plotHeight + bottomGutter;
                return SizedBox(
                  width: constraints.maxWidth,
                  height: totalHeight,
                  child: CustomPaint(
                    painter: _SpectrogramPainter(
                      image: image,
                      maxFreqHz: maxFreq,
                      durationSec: duration,
                      labelColor: labelColor,
                      gridColor: Colors.white.withValues(alpha: 0.10),
                    ),
                    size: Size(constraints.maxWidth, totalHeight),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 0, 10, 8),
            // From quiet to loud, as the colours run.
            child: Row(
              textDirection: TextDirection.ltr,
              children: [
                Text(
                  tr('-120 dBFS'),
                  style: TextStyle(color: labelColor, fontSize: 11),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      gradient: LinearGradient(colors: _legendColors()),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  tr('0 dBFS'),
                  style: TextStyle(color: labelColor, fontSize: 11),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.25)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(
                  tr('Sample Rate: {sampleRate} Hz', {'sampleRate': sampleRate}),
                  style: const TextStyle(color: labelColor, fontSize: 11),
                ),
                Text(
                  tr('Nyquist: {maxFreq} kHz', {'maxFreq': (maxFreq / 1000).toStringAsFixed(1)}),
                  style: const TextStyle(color: labelColor, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    // The plot stays black in both appearances; its controls need matching
    // contrast even when the surrounding Mornye page uses the light theme.
    final scheme = Theme.of(context).colorScheme;
    return scheme.brightness == Brightness.dark
        ? card
        : Theme(
            data: ThemeData.dark().copyWith(
              colorScheme: ColorScheme.dark(primary: scheme.primary),
            ),
            child: card,
          );
  }

  static List<Color> _legendColors() {
    return List.generate(20, (i) {
      final c = spectrogramColor(i / 19.0);
      return Color.fromARGB(255, c[0], c[1], c[2]);
    });
  }
}

class _SpectrogramPainter extends CustomPainter {
  final ui.Image image;
  final double maxFreqHz;
  final double durationSec;
  final Color labelColor;
  final Color gridColor;

  static const double leftGutter = 34;
  static const double bottomGutter = 18;

  _SpectrogramPainter({
    required this.image,
    required this.maxFreqHz,
    required this.durationSec,
    required this.labelColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTWH(
      leftGutter,
      0,
      size.width - leftGutter,
      size.height - bottomGutter,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      plot,
      Paint()..filterQuality = FilterQuality.medium,
    );

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    // Frequency axis (Y): 0 Hz at the bottom, maxFreq at the top.
    final maxKHz = maxFreqHz / 1000.0;
    if (maxKHz > 0) {
      final stepKHz = _niceStepKHz(maxKHz);
      for (double fk = 0; fk <= maxKHz + 0.001; fk += stepKHz) {
        final ratio = (fk * 1000) / maxFreqHz;
        final y = plot.bottom - ratio * plot.height;
        canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
        _drawText(
          canvas,
          fk == 0 ? '0' : '${fk.toStringAsFixed(0)}k',
          Offset(plot.left - 5, y),
          align: _TextAlignV.rightCenter,
        );
      }
    }

    if (durationSec > 0) {
      final stepSec = _niceStepSec(durationSec);
      for (double ts = 0; ts <= durationSec + 0.001; ts += stepSec) {
        final ratio = ts / durationSec;
        final x = plot.left + ratio * plot.width;
        canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), gridPaint);
        _drawText(
          canvas,
          formatDuration(Duration(seconds: ts.round())),
          Offset(x, plot.bottom + 3),
          align: _TextAlignV.topCenter,
        );
      }
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset anchor, {
    required _TextAlignV align,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: nocFontFamily,
          color: labelColor,
          fontSize: 11,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    try {
      double dx = anchor.dx;
      double dy = anchor.dy;
      switch (align) {
        case _TextAlignV.rightCenter:
          dx = anchor.dx - tp.width;
          dy = anchor.dy - tp.height / 2;
          break;
        case _TextAlignV.topCenter:
          dx = anchor.dx - tp.width / 2;
          dy = anchor.dy;
          break;
      }
      tp.paint(canvas, Offset(dx, dy));
    } finally {
      tp.dispose();
    }
  }

  static double _niceStepKHz(double maxKHz) {
    const candidates = [1.0, 2.0, 5.0, 10.0, 20.0, 50.0];
    for (final c in candidates) {
      if (maxKHz / c <= 6) return c;
    }
    return 100.0;
  }

  static double _niceStepSec(double dur) {
    const candidates = [5.0, 10.0, 15.0, 30.0, 60.0, 120.0, 300.0, 600.0];
    for (final c in candidates) {
      if (dur / c <= 6) return c;
    }
    return 1200.0;
  }

  @override
  bool shouldRepaint(covariant _SpectrogramPainter old) =>
      old.image != image ||
      old.maxFreqHz != maxFreqHz ||
      old.durationSec != durationSec ||
      old.labelColor != labelColor ||
      old.gridColor != gridColor;
}

enum _TextAlignV { rightCenter, topCenter }

/// Draws the spectrogram as the card shows it (axes, grid and the dBFS
/// legend) under a [title] and a line of [details], and encodes it as PNG.
/// [scale] multiplies the logical layout into image pixels.
Future<Uint8List> renderAudioSpectrogramPng({
  required ui.Image image,
  required String title,
  required int sampleRate,
  required double duration,
  List<String> details = const [],
  double scale = 2,
}) async {
  const labelColor = Color(0xFFB5B5B5);
  const padding = 16.0;
  const plotWidth = 800.0;
  const plotHeight = plotWidth / 2;
  const legendHeight = 8.0;
  const chartWidth = _SpectrogramPainter.leftGutter + plotWidth;
  const chartHeight = plotHeight + _SpectrogramPainter.bottomGutter;

  TextPainter text(String value, TextStyle style) => TextPainter(
    text: TextSpan(
      text: value,
      style: style.copyWith(fontFamily: nocFontFamily),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '...',
  )..layout(maxWidth: chartWidth);

  final titlePainter = text(
    title,
    const TextStyle(
      color: Colors.white,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    ),
  );
  final detailsPainter = text(
    details.join('   '),
    const TextStyle(color: labelColor, fontSize: 11),
  );
  const legendStyle = TextStyle(color: labelColor, fontSize: 11);
  final minLabel = text(tr('-120 dBFS'), legendStyle);
  final maxLabel = text(tr('0 dBFS'), legendStyle);

  final chartTop =
      padding + titlePainter.height + 4 + detailsPainter.height + 12;
  final legendTop = chartTop + chartHeight + 10;
  final legendRowHeight = math.max(legendHeight, minLabel.height);
  final width = padding * 2 + chartWidth;
  final height = legendTop + legendRowHeight + padding;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width, height),
    Paint()..color = Colors.black,
  );
  titlePainter.paint(canvas, const Offset(padding, padding));
  detailsPainter.paint(
    canvas,
    Offset(padding, padding + titlePainter.height + 4),
  );

  canvas.save();
  canvas.translate(padding, chartTop);
  _SpectrogramPainter(
    image: image,
    maxFreqHz: sampleRate / 2,
    durationSec: duration,
    labelColor: labelColor,
    gridColor: Colors.white.withValues(alpha: 0.10),
  ).paint(canvas, const Size(chartWidth, chartHeight));
  canvas.restore();

  final barLeft = padding + _SpectrogramPainter.leftGutter;
  final barStart = barLeft + minLabel.width + 8;
  final barEnd = padding + chartWidth - maxLabel.width - 8;
  final rowCenter = legendTop + legendRowHeight / 2;
  minLabel.paint(canvas, Offset(barLeft, rowCenter - minLabel.height / 2));
  maxLabel.paint(canvas, Offset(barEnd + 8, rowCenter - maxLabel.height / 2));
  final bar = Rect.fromLTRB(
    barStart,
    rowCenter - legendHeight / 2,
    barEnd,
    rowCenter + legendHeight / 2,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(bar, const Radius.circular(4)),
    Paint()
      ..shader = LinearGradient(colors: SpectrogramView._legendColors())
          .createShader(bar),
  );

  final picture = recorder.endRecording();
  final rendered = await picture.toImage(
    (width * scale).round(),
    (height * scale).round(),
  );
  picture.dispose();
  try {
    final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      throw StateError('Could not encode the spectrogram image');
    }
    return bytes.buffer.asUint8List();
  } finally {
    rendered.dispose();
  }
}
