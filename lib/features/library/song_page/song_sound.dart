// From Mornye (lib/widgets/song_details/song_sound.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// its own names and imports.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/format.dart';
import '../../../core/tr.dart';
import '../../../data/models/track.dart';
import '../../../third_party/mornye/glass_sheet.dart';
import '../../playback/analysis/audio_analysis.dart';
import '../../playback/analysis/audio_analysis_card.dart';
import '../../playback/analysis/hires_report.dart';
import '../../playback/analysis/hires_report_view.dart';
import '../../../third_party/mornye/material/expressive_button.dart';
import 'fact_run.dart';
import 'fact_tile.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/material/material_layer.dart';
import 'song_sound_check.dart';
import 'song_verdict.dart';
import 'sound_picture.dart';

/// What the page knows about a song's sound before anything is read.
@immutable
class SongSoundFacts {
  const SongSoundFacts({
    required this.title,
    required this.details,
    required this.format,
    required this.length,
    required this.kiloHertz,
    required this.lossy,
    required this.track,
    this.gains = const [],
    this.peaks = const [],
  });

  /// "24-bit, 96 kHz" or "320 kbps".
  final String title;

  /// "FLAC, 2,911 kbps, 3:42".
  final String details;
  final String format;
  final String? length;
  final double kiloHertz;
  final bool lossy;
  final Track track;

  /// The file's ReplayGain tags, as name and value.
  final List<(String, String)> gains;
  final List<(String, String)> peaks;
}

/// The page's Sound section: the quality in words, the sound as a drawing,
/// and after a check what it found, in one sentence and in numbers.
class SongSoundSection extends ConsumerStatefulWidget {
  const SongSoundSection({
    super.key,
    required this.check,
    required this.facts,
    required this.actions,
    this.playing = false,
    this.gone = false,
    this.columns = 2,
  });

  final SongSoundCheck check;
  final SongSoundFacts facts;
  final FactActions actions;
  final bool playing;
  final bool gone;
  final int columns;

  @override
  ConsumerState<SongSoundSection> createState() => _SongSoundSectionState();
}

class _SongSoundSectionState extends ConsumerState<SongSoundSection> {
  bool _all = false;
  bool _saving = false;

  @override
  void didUpdateWidget(SongSoundSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.facts.track.uri != widget.facts.track.uri) _all = false;
  }

  void _check() {
    unawaited(HapticFeedback.lightImpact());
    setState(() => _all = false);
    unawaited(widget.check.check());
  }

  void _copyQuality() {
    widget.actions.copy('${widget.facts.title}, ${widget.facts.details}');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(tr('Copied to clipboard')),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _save(AudioAnalysis data) async {
    if (_saving) return;
    setState(() => _saving = true);
    final image = await ref.read(audioAnalysisServiceProvider).picture(data, 0);
    await saveSpectrogram(widget.facts.track, data, image);
    if (mounted) setState(() => _saving = false);
  }

  /// A sheet in the page's own colours.
  void _sheet(String title, List<Widget> children, double margin) {
    final themes = InheritedTheme.capture(
      from: context,
      to: Navigator.of(context, rootNavigator: true).context,
    );
    unawaited(
      showMornyeGlassSheet<void>(
        context,
        builder: (_) => themes.wrap(
          MornyeScrollableSheet(
            builder: (context, controller) => MornyeSheetFrame(
              title: title,
              child: ListView(
                controller: controller,
                padding: EdgeInsets.fromLTRB(
                  margin,
                  4,
                  margin,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The analysis with its colours, axes and channels.
  void _showPicture() => _sheet(tr('Audio Quality Analysis'), [
    AudioAnalysisCard(track: widget.facts.track),
  ], 12);

  void _showReport(HiResCheckResult result) {
    final track = widget.facts.track;
    _sheet(tr('Hi-Res Authenticity'), [
      HiResReportView(result: result),
      const SizedBox(height: 20),
      ExpressiveButton(
        tonal: true,
        onPressed: () => SharePlus.instance.share(
          ShareParams(
            text:
                '${tr('Hi-Res Authenticity')}\n'
                '${HiResReportContent.of(result).text(name: '${track.displayArtist} - ${track.title}')}',
            subject: tr('Hi-Res Authenticity'),
          ),
        ),
        icon: const LookIcon(Icons.share_rounded),
        child: Text(tr('Share report')),
      ),
    ], 24);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.check,
    builder: (context, _) {
      final data = widget.check.data;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SongSectionHeading(tr('Sound')),
          FactRun(
            columns: widget.columns,
            cells: [
              FactCell(
                'sound',
                _card(context),
                wide: true,
                resizesItself: true,
              ),
              if (data != null) ..._numbers(context, data),
              ..._tags(widget.facts.gains),
              // The peaks wait behind All numbers, which takes a check.
              if (_all && data != null || !widget.check.canCheck)
                ..._tags(widget.facts.peaks),
              if (data != null)
                FactCell('sound-tools', _tools(context, data), wide: true),
            ],
          ),
        ],
      );
    },
  );

  Widget _card(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final check = widget.check;
    final facts = widget.facts;
    final data = check.data;
    final result = check.report;
    final cut = data != null && SongVerdict.isCut(data, result);
    final reach = data == null ? null : SongVerdict.reachOf(data, result);
    final SongVerdict? verdict;
    if (check.unsupportedCodec case final codec?) {
      verdict = SongVerdict(
        HiResLevel.info,
        tr('Unsupported audio format'),
        codec,
      );
    } else if (check.error case final error?) {
      verdict = SongVerdict(HiResLevel.warning, error);
    } else if (data != null) {
      verdict = SongVerdict.of(
        data: data,
        result: result,
        format: facts.format,
        lossy: facts.lossy,
      );
    } else {
      verdict = null;
    }
    final title = SongTextStyles.heading(context).copyWith(
      fontSize: isDesktopPlatform ? 22 : 25,
      height: isDesktopPlatform ? 27 / 22 : 30 / 25,
      letterSpacing: -0.4,
      fontWeight: FontWeight.w700,
    );
    Widget picture = SoundPicture(
      kiloHertz: facts.kiloHertz,
      map: check.map,
      lossy: facts.lossy,
      gone: widget.gone,
      moves: widget.playing,
      working: check.working,
      watched: check.watched,
      reach: data == null ? null : reach! / (data.sampleRate / 2),
      reachLabel: reach == null
          ? null
          : cut
          ? tr('Nothing above {frequency}', {
              'frequency': SongVerdict.frequency(reach),
            })
          : tr('Up to {frequency}', {
              'frequency': SongVerdict.frequency(reach),
            }),
      cut: cut,
      end: facts.length,
    );
    // The same widgets with and without numbers, or the drawing would start
    // over when they come.
    final opens = data != null;
    picture = Semantics(
      button: opens ? true : null,
      label: opens ? tr('Audio Quality Analysis') : null,
      child: MouseRegion(
        cursor: opens && isDesktopPlatform
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        child: GestureDetector(
          behavior: opens
              ? HitTestBehavior.opaque
              : HitTestBehavior.deferToChild,
          onTap: opens ? _showPicture : null,
          child: picture,
        ),
      ),
    );
    return Material(
      color: FactTile.fill(context),
      shape: FactTile.shape,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: MergeSemantics(
                    child: Semantics(
                      button: true,
                      onTapHint: tr('Copy value'),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _copyQuality,
                        onLongPress: () => widget.actions.menu(
                          tr('Audio quality'),
                          '${facts.title}, ${facts.details}',
                          null,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            RollingWords(facts.title, style: title),
                            RollingWords(
                              facts.details,
                              style: SongTextStyles.label(context).copyWith(
                                color: scheme.onSurfaceVariant,
                                fontSize: 14.5,
                                height: 20 / 14.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (check.canCheck && !widget.gone) ...[
                  const SizedBox(width: 12),
                  SongPill(
                    label: check.working
                        ? tr('Checking…')
                        : check.isDone
                        ? tr('Checked')
                        : tr('Check'),
                    tooltip: check.isDone ? tr('Check again') : null,
                    quiet: check.isDone,
                    onPressed: check.working ? null : _check,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            picture,
            SongVerdictLine(
              verdict: verdict,
              onTap: result != null && data != null
                  ? () => _showReport(result)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  static String _minus(String value) =>
      value.startsWith('-') ? '\u2212${value.substring(1)}' : value;

  static String _level(double value, String unit, [int digits = 1]) =>
      '${_minus(value.toStringAsFixed(digits))} $unit';

  Iterable<FactCell> _tags(List<(String, String)> tags) => [
    for (final (label, value) in tags)
      widget.actions.cell(label, label, _minus(value), copied: value),
  ];

  List<FactCell> _numbers(BuildContext context, AudioAnalysis data) {
    final cell = widget.actions.cell;
    final result = widget.check.report;
    final report = result?.report;
    final channels = [
      for (final stats in data.channels)
        if (stats.peakDb case final peak?) _minus(peak.toStringAsFixed(1)),
    ];
    return [
      if (data.lufs case final lufs?)
        cell('lufs', tr('Loudness'), _level(lufs, 'LUFS')),
      if (data.dynamicRange case final range?)
        cell('range', tr('Dynamic range'), _level(range, 'dB')),
      if (data.peakDb case final peak?)
        cell('peak', tr('Highest peak'), _level(peak, 'dB')),
      cell(
        'clipping',
        tr('Clipping'),
        data.clipped > 0
            ? tr('{count, plural, =1{1 sample} other{{count} samples}}', {
                'count': data.clipped,
              })
            : tr('None'),
      ),
      if (_all) ...[
        if (data.truePeakDb case final peak?)
          cell('true-peak', tr('True peak'), _level(peak, 'dBTP')),
        if (data.rmsDb case final rms?)
          cell('rms', tr('Average level (RMS)'), _level(rms, 'dB')),
        cell(
          'reach',
          tr('Highest sound'),
          SongVerdict.frequency(SongVerdict.reachOf(data, result)),
        ),
        cell(
          'limit',
          tr('Highest possible'),
          SongVerdict.frequency(data.sampleRate / 2),
        ),
        if (channels.length > 1 && channels.length < 9)
          cell(
            'channel-peaks',
            tr('Peak per channel'),
            '${channels.join(', ')} dB',
            wide: channels.length > 2,
          ),
        if (data.channels.isNotEmpty)
          cell('channels', tr('Channels'), switch (data.channels.length) {
            1 => tr('Mono'),
            2 => tr('Stereo'),
            final more => '$more',
          }),
        cell(
          'samples',
          tr('Samples'),
          formatCount(data.frames),
          copied: '${data.frames}',
        ),
        if (result != null &&
            result.declaredBitDepth > 0 &&
            result.effectiveBitDepth > 0)
          cell(
            'bits',
            tr('Bits in use'),
            tr('{number} of {total}', {
              'number': '${result.effectiveBitDepth}',
              'total': '${result.declaredBitDepth}',
            }),
          ),
        if (report?.integrityStatus == 'verified')
          cell(
            'intact',
            tr('Matches its checksum'),
            tr('Intact'),
            copied: report!.computedMd5.isEmpty ? null : report.computedMd5,
          ),
      ],
    ];
  }

  Widget _tools(BuildContext context, AudioAnalysis data) {
    final buttons = [
      RunButton(
        label: _all ? tr('Fewer numbers') : tr('All numbers'),
        onPressed: () => setState(() => _all = !_all),
      ),
      RunButton(
        label: tr('Save picture'),
        icon: Icons.save_alt_rounded,
        onPressed: _saving ? null : () => _save(data),
      ),
    ];
    return RunButtons(buttons: buttons);
  }
}
