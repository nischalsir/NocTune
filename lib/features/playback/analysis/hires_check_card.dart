// From Mornye (lib/widgets/hires_check_card.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// it asks NocTune's own checker, and the report is copied rather than sent
// to another app.

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio_format.dart';
import '../../../core/tr.dart';
import '../../../data/models/track.dart';
import '../../../third_party/mornye/action_button.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/motion.dart';
import 'audio_analysis.dart';
import 'audio_analysis_card.dart';
import 'hires_report.dart';
import 'hires_report_view.dart';

/// On-demand inspection of one whole FLAC, ALAC or WAV file: integrity, real
/// bit depth, frequency range and traces of lossy compression.
class HiResCheckCard extends ConsumerStatefulWidget {
  const HiResCheckCard({super.key, required this.track});

  final Track track;

  /// Only lossless files make claims this can check.
  static bool supports(Track track) =>
      AudioAnalysisService.supports(track) && isLossless(track.codec);

  @override
  ConsumerState<HiResCheckCard> createState() => _HiResCheckCardState();
}

class _HiResCheckCardState extends ConsumerState<HiResCheckCard> {
  HiResCheckResult? _result;
  AnalysisRequest<HiResCheckResult>? _running;
  String? _error;
  Timer? _copied;

  @override
  void didUpdateWidget(HiResCheckCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.uri == widget.track.uri) return;
    _running?.cancel();
    _running = null;
    _result = null;
    _error = null;
  }

  @override
  void dispose() {
    _running?.cancel();
    _running = null;
    _copied?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    final request = ref
        .read(audioAnalysisServiceProvider)
        .inspect(widget.track);
    setState(() {
      _running = request;
      _error = null;
    });
    HiResCheckResult? result;
    String? error;
    try {
      result = await request.result;
    } on UnsupportedAudioException {
      error = tr('Only FLAC, ALAC and WAV files can be checked');
    } on AudioAnalysisException catch (e) {
      error = tr('Hi-Res check failed: {e}', {'e': e.message});
    }
    // Another check, or another song, has taken its place.
    if (!mounted || _running != request) return;
    setState(() {
      _running = null;
      _result = result;
      _error = error;
    });
  }

  Future<void> _copy(HiResCheckResult result) async {
    final track = widget.track;
    final report = HiResReportContent.of(result)
        .text(name: '${track.title} – ${track.displayArtist}');
    await Clipboard.setData(
      ClipboardData(text: 'Hi-Res Authenticity\n$report'),
    );
    if (!mounted) return;
    _copied?.cancel();
    setState(() {
      _copied = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = null);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final result = _result;
    Widget glyph(IconData icon, String label, VoidCallback onPressed) =>
        Tooltip(
          message: label,
          child: CupertinoButton(
            padding: const EdgeInsets.all(12),
            onPressed: onPressed,
            child: LookIcon(
              icon,
              color: colors.onSurfaceVariant,
              size: 22,
              semanticLabel: label,
            ),
          ),
        );
    Widget secondary(String text) => Text(
      text,
      style: TextStyle(
        color: colors.onSurfaceVariant,
        fontSize: 15,
        height: 1.35,
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Hi-Res Authenticity'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (_running != null)
              const CupertinoActivityIndicator()
            else if (result != null || _error != null) ...[
              if (result != null)
                glyph(
                  _copied == null
                      ? CupertinoIcons.doc_on_doc
                      : CupertinoIcons.checkmark,
                  _copied == null ? tr('Copy report') : tr('Report copied'),
                  () => _copy(result),
                ),
              glyph(CupertinoIcons.refresh, tr('Re-analyze'), _check),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (_running != null)
          secondary(
            tr('Reading the whole file. Long tracks take a little longer.'),
          )
        else if (_error case final error?)
          Text(error, style: TextStyle(color: colors.error, fontSize: 15))
        else if (result == null) ...[
          secondary(
            tr(
              'Reads the whole file and checks its integrity, real bit depth, '
              'frequency range and traces of lossy compression.',
            ),
          ),
          const SizedBox(height: 20),
          MornyeActionButton(
            kind: MornyeActionKind.tonal,
            icon: CupertinoIcons.search,
            label: tr('Check'),
            onPressed: _check,
          ),
        ] else
          HiResReportView(result: result),
      ],
    );
    return AnalysisSurface(
      child: Padding(
        padding: const EdgeInsets.all(20),
        // The card grows to its report rather than jumping. A zero-length
        // AnimatedSize re-dirties itself during layout.
        child: MediaQuery.disableAnimationsOf(context)
            ? content
            : AnimatedSize(
                duration: MornyeMotion.standard.duration,
                curve: MornyeMotion.standard.curve,
                alignment: Alignment.topCenter,
                child: content,
              ),
      ),
    );
  }
}
