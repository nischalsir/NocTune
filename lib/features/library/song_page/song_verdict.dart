// From Mornye (lib/widgets/song_details/song_verdict.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/onboarding/onboarding_shapes.dart';
import '../../playback/analysis/audio_analysis.dart';
import '../../playback/analysis/hires_report.dart';
import 'fact_tile.dart';
import '../../../third_party/mornye/material/material_layer.dart';

/// What a check says about a song in one sentence.
@immutable
class SongVerdict {
  const SongVerdict(this.level, this.title, [this.body]);

  final HiResLevel level;
  final String title;
  final String? body;

  /// A frequency as words: "20 kHz", "17.4 kHz".
  static String frequency(double hertz) {
    final kilo = (hertz / 100).round() / 10;
    return '${kilo == kilo.roundToDouble() ? kilo.round() : kilo} kHz';
  }

  /// The highest tone of the file: the Hi-Res checker's where it read it.
  static double reachOf(AudioAnalysis data, HiResCheckResult? result) {
    final limit = data.sampleRate / 2;
    final read = result?.cutoffFrequencyHz ?? 0.0;
    final cutoff = read > 0 ? read : data.cutoffHz ?? 0;
    return cutoff <= 0 || cutoff > limit ? limit : cutoff;
  }

  /// Whether a good part of what the file can hold is empty.
  static bool isCut(AudioAnalysis data, HiResCheckResult? result) =>
      reachOf(data, result) < data.sampleRate / 2 * 0.8;

  /// The Hi-Res checker's words where it read the file, else what the
  /// spectrum of a [lossy] file says about it.
  static SongVerdict of({
    required AudioAnalysis data,
    required HiResCheckResult? result,
    required String format,
    required bool lossy,
  }) {
    if (result != null) {
      final content = HiResReportContent.of(result);
      return SongVerdict(content.level, content.title, content.body);
    }
    final hertz = reachOf(data, result);
    final reach = frequency(hertz);
    if (!lossy && !isCut(data, result)) {
      return SongVerdict(
        HiResLevel.ok,
        tr('Up to {frequency}', {'frequency': reach}),
      );
    }
    if (lossy && hertz >= data.sampleRate / 2 * 0.98) {
      return SongVerdict(
        HiResLevel.ok,
        tr('Normal for {format}', {'format': format}),
      );
    }
    // Codecs keep up to 15 to 20 kHz at the bitrates music is sold in.
    return lossy && hertz >= 15000
        ? SongVerdict(
            HiResLevel.ok,
            tr('Normal for {format}', {'format': format}),
            tr('{format} leaves out what lies above {frequency}.', {
              'format': format,
              'frequency': reach,
            }),
          )
        : SongVerdict(
            HiResLevel.info,
            tr('Nothing above {frequency}', {'frequency': reach}),
            tr('Low bitrates and old recordings sound like this.'),
          );
  }

  @override
  bool operator ==(Object other) =>
      other is SongVerdict &&
      level == other.level &&
      title == other.title &&
      body == other.body;

  @override
  int get hashCode => Object.hash(level, title, body);
}

/// A [SongVerdict] that opens under the drawing and folds away with it.
class SongVerdictLine extends StatefulWidget {
  const SongVerdictLine({super.key, required this.verdict, this.onTap});

  final SongVerdict? verdict;

  /// Opens the whole report.
  final VoidCallback? onTap;

  @override
  State<SongVerdictLine> createState() => _SongVerdictLineState();
}

class _SongVerdictLineState extends State<SongVerdictLine>
    with TickerProviderStateMixin {
  static final _open = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 260,
    ratio: 0.8,
  );
  static final _land = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 240,
    ratio: 0.5,
  );

  late final _room = AnimationController.unbounded(
    vsync: this,
    value: widget.verdict == null ? 0 : 1,
  );
  late final _badge = AnimationController.unbounded(
    vsync: this,
    value: widget.verdict == null ? 0 : 1,
  );

  /// The words stay while the line folds away.
  late SongVerdict? _shown = widget.verdict;

  void _spring(
    AnimationController controller,
    SpringDescription spring,
    double to,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = to;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        MotionPace.spring(spring),
        controller.value,
        to,
        controller.velocity,
        snapToEnd: true,
      ),
    );
  }

  @override
  void didUpdateWidget(SongVerdictLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.verdict == widget.verdict) return;
    if (widget.verdict != null) _shown = widget.verdict;
    _spring(_room, _open, widget.verdict == null ? 0 : 1);
    if (oldWidget.verdict == null) _badge.value = 0;
    _spring(_badge, _land, widget.verdict == null ? 0 : 1);
  }

  @override
  void dispose() {
    _room.dispose();
    _badge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null) return const SizedBox(width: double.infinity);
    final scheme = Theme.of(context).colorScheme;
    final serious = shown.level == HiResLevel.bad;
    final onTap = widget.verdict == null ? null : widget.onTap;
    Widget line = Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 46,
            child: CustomPaint(
              painter: _BadgePainter(
                along: _badge,
                level: shown.level,
                color: serious ? scheme.error : scheme.primary,
                ink: serious ? scheme.onError : scheme.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                RollingWords(
                  shown.title,
                  style: SongTextStyles.value(context)
                      .copyWith(fontWeight: FontWeight.w700),
                ),
                if (shown.body case final body?)
                  RollingWords(
                    body,
                    style: SongTextStyles.label(context)
                        .copyWith(fontSize: 13.5, height: 18.5 / 13.5),
                  ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 8),
            AppIcon(
              Icons.chevron_right_rounded,
              size: 22,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    if (onTap != null) {
      line = MergeSemantics(
        child: Semantics(
          button: true,
          child: MouseRegion(
            cursor: isDesktopPlatform
                ? SystemMouseCursors.click
                : MouseCursor.defer,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: line,
            ),
          ),
        ),
      );
    }
    return SizeTransition(
      sizeFactor: _room,
      alignment: AlignmentDirectional.topStart,
      child: FadeTransition(
        opacity: _room.drive(
          Animatable.fromCallback((room) => (room * 1.5).clamp(0.0, 1.0)),
        ),
        child: line,
      ),
    );
  }
}

class _BadgePainter extends CustomPainter {
  _BadgePainter({
    required this.along,
    required this.level,
    required this.color,
    required this.ink,
  }) : super(repaint: along);

  final Animation<double> along;
  final HiResLevel level;
  final Color color;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final grown = along.value.clamp(0.0, 1.3);
    if (grown <= 0) return;
    final middle = size.center(Offset.zero);
    final shape = switch (level) {
      HiResLevel.ok => SoftShape.cookie9,
      HiResLevel.info => SoftShape.cookie6,
      HiResLevel.warning || HiResLevel.bad => SoftShape.burst,
    };
    canvas.drawPath(
      placePath(
        shape.path,
        middle.dx,
        middle.dy,
        size.shortestSide / 2 * grown,
        (1 - grown.clamp(0.0, 1.0)) * -1.6,
      ),
      Paint()..color = color,
    );
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..scale(grown);
    switch (level) {
      case HiResLevel.ok:
        canvas.drawPath(
          Path()
            ..moveTo(-7.5, 0.5)
            ..lineTo(-2.5, 5.8)
            ..lineTo(7.8, -5.2),
          stroke,
        );
      case HiResLevel.info:
        canvas
          ..drawLine(const Offset(0, -1.5), const Offset(0, 8.5), stroke)
          ..drawLine(const Offset(0, -8.5), const Offset(0, -8.3), stroke);
      case HiResLevel.warning || HiResLevel.bad:
        canvas
          ..drawLine(const Offset(0, -9), const Offset(0, 1.6), stroke)
          ..drawLine(const Offset(0, 8.4), const Offset(0, 8.6), stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BadgePainter oldDelegate) =>
      along != oldDelegate.along ||
      level != oldDelegate.level ||
      color != oldDelegate.color ||
      ink != oldDelegate.ink;
}
