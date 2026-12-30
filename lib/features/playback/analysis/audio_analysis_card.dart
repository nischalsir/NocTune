// From Mornye (lib/widgets/audio_analysis_widget.dart and
// lib/widgets/audio_analysis_info_card.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// it shows what NocTune's own analysis found, with every channel at hand,
// and has no comparison of two files.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/audio_format.dart';
import '../../../core/format.dart';
import '../../../core/tr.dart';
import '../../../data/models/track.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/motion.dart';
import '../../../third_party/spotiflac/mornye_theme.dart';
import 'audio_analysis.dart';
import 'spectrogram_view.dart';

/// Saves [picture], a [plane] of [data], where the user likes, and lets go of
/// it. False if nothing was written.
Future<bool> saveSpectrogram(
  Track track,
  AudioAnalysis data,
  ui.Image picture, [
  int plane = 0,
]) async {
  final name = '${track.displayArtist} - ${track.title}'.replaceAll(
    RegExp(r'[\\/:*?"<>|\x00-\x1F]'),
    '_',
  );
  try {
    final bytes = await renderAudioSpectrogramPng(
      image: picture,
      title: name,
      sampleRate: data.sampleRate,
      duration: data.seconds,
      details: [
        tr('Sample Rate: {sampleRate} Hz', {'sampleRate': data.sampleRate}),
        tr('Nyquist: {nyquist} kHz', {
          'nyquist': (data.nyquist / 1000).toStringAsFixed(1),
        }),
        if (plane > 0) tr('Ch {plane}', {'plane': plane}),
      ],
    );
    final to = await FilePicker.saveFile(
      fileName: plane == 0
          ? '${name}_spectrogram.png'
          : '${name}_spectrogram_ch$plane.png',
      bytes: bytes,
      mimeType: 'image/png',
    );
    return to != null;
  } on Exception {
    return false;
  } finally {
    picture.dispose();
  }
}

/// Measures a song's levels and draws its spectrogram when asked to.
class AudioAnalysisCard extends ConsumerStatefulWidget {
  const AudioAnalysisCard({super.key, required this.track});

  final Track track;

  @override
  ConsumerState<AudioAnalysisCard> createState() => _AudioAnalysisCardState();
}

class _AudioAnalysisCardState extends ConsumerState<AudioAnalysisCard> {
  AudioAnalysis? _data;
  ui.Image? _picture;
  String? _error;
  String? _unsupported;
  AnalysisRequest<AudioAnalysis>? _running;
  bool _again = false;

  /// The plane shown: 0 is all channels together.
  int _plane = 0;
  bool _drawing = false;
  bool _saving = false;
  Timer? _saved;

  /// Counts the questions asked, so an answer to an earlier one is dropped.
  int _question = 0;

  AudioAnalysisService get _service => ref.read(audioAnalysisServiceProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_lookUp());
  }

  @override
  void didUpdateWidget(AudioAnalysisCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.uri == widget.track.uri) return;
    _reset();
    _error = _unsupported = null;
    unawaited(_lookUp());
  }

  @override
  void dispose() {
    _question++;
    _running?.cancel();
    _saved?.cancel();
    _picture?.dispose();
    super.dispose();
  }

  void _reset() {
    _question++;
    _running?.cancel();
    _running = null;
    _picture?.dispose();
    _picture = null;
    _data = null;
    _plane = 0;
    _drawing = false;
  }

  Future<void> _lookUp() async {
    final question = ++_question;
    final data = await _service.cached(widget.track);
    if (data != null) await _show(data, question);
  }

  Future<void> _analyze() async {
    _again = _data != null;
    setState(() {
      _reset();
      _error = null;
    });
    final question = ++_question;
    final request = _service.measure(widget.track);
    setState(() => _running = request);
    try {
      await _show(await request.result, question);
    } on UnsupportedAudioException catch (e) {
      if (question == _question) {
        setState(() {
          _unsupported = e.codec;
          _running = null;
        });
      }
    } on Exception catch (e) {
      if (question == _question) {
        setState(() {
          _error = e is AudioAnalysisException && e.message.isNotEmpty
              ? e.message
              : tr('This song could not be read');
          _running = null;
        });
      }
    }
  }

  /// The numbers come with their picture, in one piece.
  Future<void> _show(AudioAnalysis data, int question) async {
    if (question != _question) return;
    final picture = await _service.picture(data, 0);
    if (question != _question) return picture.dispose();
    setState(() {
      _data = data;
      _picture = picture;
      _running = null;
    });
  }

  Future<void> _choosePlane(int plane) async {
    final data = _data;
    if (data == null || plane == _plane) return;
    final question = ++_question;
    setState(() {
      _plane = plane;
      _drawing = true;
    });
    final picture = await _service.picture(data, plane);
    if (question != _question) return picture.dispose();
    setState(() {
      _picture?.dispose();
      _picture = picture;
      _drawing = false;
    });
  }

  Future<void> _save() async {
    final data = _data;
    final picture = _picture?.clone();
    if (data == null || picture == null) return;
    setState(() => _saving = true);
    final saved = await saveSpectrogram(widget.track, data, picture, _plane);
    if (!mounted) return;
    _saved?.cancel();
    setState(() {
      _saving = false;
      _saved = saved
          ? Timer(const Duration(seconds: 2), () {
              if (mounted) setState(() => _saved = null);
            })
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final (state, card) = _content(context);
    final fade = still ? MotionSpec.still : MornyeMotion.effects;
    final swap = AnimatedSwitcher(
      duration: fade.duration,
      switchInCurve: fade.curve,
      switchOutCurve: fade.leaving,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(key: ValueKey(state), child: card),
    );
    // The card eases between idle, working and its result. A zero-length
    // AnimatedSize re-dirties itself during layout.
    return still
        ? swap
        : AnimatedSize(
            duration: MornyeMotion.standard.duration,
            curve: MornyeMotion.standard.curve,
            alignment: Alignment.topCenter,
            child: swap,
          );
  }

  (String, Widget) _content(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Text title() => Text(
      tr('Audio Quality Analysis'),
      style: TextStyle(
        color: colors.onSurface,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
    );
    Text line(String text, double size) => Text(
      text,
      style: TextStyle(color: colors.onSurfaceVariant, fontSize: size),
    );
    if (_unsupported case final codec?) {
      return (
        'unsupported',
        AnalysisSurface(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title(),
                const SizedBox(height: 4),
                line(
                  tr('Unsupported audio format: {codec}', {'codec': codec}),
                  13,
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_running != null) {
      return (
        'analyzing',
        AnalysisSurface(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CupertinoActivityIndicator(radius: 12),
                  const SizedBox(height: 12),
                  line(
                    _again
                        ? tr('Re-analyzing audio...')
                        : tr('Analyzing audio...'),
                    13,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (_error case final error?) {
      return (
        'error',
        AnalysisSurface(
          color: colors.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                LookIcon(Icons.error_outline, color: colors.onErrorContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    error,
                    style: TextStyle(
                      color: colors.onErrorContainer,
                      fontSize: 13,
                    ),
                  ),
                ),
                IconButton(
                  icon: const LookIcon(Icons.refresh, size: 20),
                  tooltip: tr('Re-analyze'),
                  color: colors.onErrorContainer,
                  onPressed: _analyze,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final data = _data;
    final picture = _picture;
    if (data == null || picture == null) {
      return (
        'idle',
        AnalysisSurface(
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: _analyze,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title(),
                          const SizedBox(height: 2),
                          line(
                            tr(
                              'Verify lossless quality with spectrum analysis',
                            ),
                            12,
                          ),
                        ],
                      ),
                    ),
                    LookIcon(Icons.chevron_right, color: colors.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return (
      'result',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Levels(track: widget.track, data: data, onAgain: _analyze),
          const SizedBox(height: 12),
          SpectrogramView(
            image: picture,
            sampleRate: data.sampleRate,
            maxFreq: data.nyquist,
            duration: data.seconds,
            channels: data.channels.length,
            selectedChannel: _plane - 1,
            channelLoading: _drawing,
            onChannelChanged: (channel) => _choosePlane(channel + 1),
            onSave: _saving || _drawing ? null : _save,
            saved: _saved != null,
          ),
        ],
      ),
    );
  }
}

/// The soft box a card of the sheet sits in.
class AnalysisSurface extends StatelessWidget {
  const AnalysisSurface({super.key, this.color, required this.child});

  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? MornyeTheme.controlFill(context),
    borderRadius: BorderRadius.circular(28),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// The numbers of an analysis.
class _Levels extends StatelessWidget {
  const _Levels({
    required this.track,
    required this.data,
    required this.onAgain,
  });

  final Track track;
  final AudioAnalysis data;
  final VoidCallback onAgain;

  static String _db(double? value, [String unit = 'dB']) =>
      value == null ? tr('Silence') : '${value.toStringAsFixed(2)} $unit';

  static String _count(int n) => n >= 1000000
      ? '${(n / 1000000).toStringAsFixed(1)}M'
      : n >= 1000
      ? '${(n / 1000).toStringAsFixed(1)}K'
      : '$n';

  static String _channel(ChannelLevels levels) {
    final (:peakDb, :rmsDb, :peakCount) = levels;
    if (peakDb == null || rmsDb == null) return tr('Silence');
    return [
      'P ${peakDb.toStringAsFixed(1)}',
      'R ${rmsDb.toStringAsFixed(1)}',
      tr('DR {peakDb}', {'peakDb': (peakDb - rmsDb).toStringAsFixed(1)}),
      if (peakCount > 0 && peakDb >= -0.1)
        tr('Clip {count}', {'count': _count(peakCount)}),
    ].join(' / ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final container = p.extension(track.fileName).replaceFirst('.', '');
    final bitrate = track.sizeBytes > 0 && data.seconds > 0
        ? track.sizeBytes * 8 / data.seconds
        : null;
    final cutoff = data.cutoffHz;
    final note = TextStyle(color: colors.onSurfaceVariant, fontSize: 12);
    Widget chips(List<(IconData, String, String)> facts) => Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
        for (final (icon, label, value) in facts)
          _Metric(icon: icon, label: label, value: value),
      ],
    );
    final divider = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Divider(color: MornyeTheme.metadataDividerColor(context)),
    );
    return AnalysisSurface(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Audio Quality Analysis'),
                    style: TextStyle(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
                IconButton(
                  icon: const LookIcon(Icons.refresh, size: 20),
                  tooltip: tr('Re-analyze'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  color: colors.onSurfaceVariant,
                  onPressed: onAgain,
                ),
              ],
            ),
            const SizedBox(height: 12),
            chips([
              (Icons.memory, tr('Codec'), codecLabel(track.codec)),
              if (container.isNotEmpty)
                (
                  Icons.inventory_2_outlined,
                  tr('Container'),
                  container.toUpperCase(),
                ),
              (
                Icons.graphic_eq,
                tr('Sample Rate'),
                '${(data.sampleRate / 1000).toStringAsFixed(1)} kHz',
              ),
              // Lossy formats store no bit depth.
              if (data.bitDepth > 0)
                (Icons.audio_file, tr('Bit Depth'), '${data.bitDepth}-bit'),
              (Icons.data_object, tr('Decoded Format'), tr('32-bit float')),
              if (bitrate != null)
                (
                  Icons.speed,
                  tr('Average file bitrate'),
                  bitrate >= 1000000
                      ? tr('{bitrate} Mbps', {
                          'bitrate': (bitrate / 1000000).toStringAsFixed(2),
                        })
                      : '${bitrate ~/ 1000} kbps',
                ),
              (
                Icons.surround_sound,
                tr('Channels'),
                switch (data.channels.length) {
                  1 => tr('Mono'),
                  2 => tr('Stereo'),
                  final count => '$count',
                },
              ),
              (
                Icons.timer_outlined,
                tr('Duration'),
                formatDuration(
                  Duration(milliseconds: (data.seconds * 1000).round()),
                ),
              ),
              (
                Icons.multiline_chart,
                tr('Nyquist'),
                '${(data.nyquist / 1000).toStringAsFixed(1)} kHz',
              ),
              if (track.sizeBytes > 0)
                (
                  Icons.storage,
                  tr('Size'),
                  tr('{sizeBytes} MB', {
                    'sizeBytes': (track.sizeBytes / (1024 * 1024))
                        .toStringAsFixed(1),
                  }),
                ),
            ]),
            if (bitrate != null) ...[
              const SizedBox(height: 8),
              Text(
                tr(
                  'Includes tags and container overhead. It can differ from the '
                  'audio stream bitrate and is not the Bluetooth bitrate.',
                ),
                style: note,
              ),
            ],
            divider,
            chips([
              (Icons.trending_up, tr('Dynamic Range'), _db(data.dynamicRange)),
              (Icons.show_chart, tr('Peak'), _db(data.peakDb)),
              (Icons.equalizer, tr('RMS'), _db(data.rmsDb)),
              if (data.lufs case final lufs?)
                (
                  Icons.volume_up_outlined,
                  tr('LUFS'),
                  tr('{lufs} LUFS', {'lufs': lufs.toStringAsFixed(1)}),
                ),
              (
                Icons.warning_amber_outlined,
                tr('True Peak'),
                _db(data.truePeakDb, 'dBTP'),
              ),
              (
                Icons.report_gmailerrorred_outlined,
                tr('Clipping'),
                data.clipped == 0 ? tr('No clipping') : _count(data.clipped),
              ),
              (
                Icons.filter_alt_outlined,
                tr('Spectral Cutoff'),
                cutoff == null
                    ? tr('Not detected')
                    : '${(cutoff / 1000).toStringAsFixed(1)} kHz',
              ),
              (Icons.numbers, tr('Samples'), _count(data.frames)),
            ]),
            if (data.channels.length > 1) ...[
              divider,
              Text(
                tr('Per-channel Stats'),
                style: note.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              chips([
                for (final (index, levels) in data.channels.indexed)
                  (
                    Icons.surround_sound,
                    tr('Ch {index}', {'index': index + 1}),
                    _channel(levels),
                  ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LookIcon(icon, size: 14, color: colors.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(
              '$label: ',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
            ),
            Flexible(
              child: Text(
                value,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
