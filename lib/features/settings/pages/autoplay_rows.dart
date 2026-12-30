// Parts from Mornye. See lib/third_party/mornye/LICENSE. Changed for NocTune:
// built from NocTune's settings rows and dialogs.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/autoplay_ranker.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/mornye/song_analysis.dart';
import '../../playback/autoplay_learning.dart';
import '../../playback/playback_options.dart';
import '../settings_actions.dart';

/// How autoplay picks songs, what it may learn, how far it is, and ways to
/// make it forget.
class AutoplayRows extends ConsumerStatefulWidget {
  const AutoplayRows({super.key});

  @override
  ConsumerState<AutoplayRows> createState() => _AutoplayRowsState();
}

class _AutoplayRowsState extends ConsumerState<AutoplayRows> {
  late final AutoplayLearning? _learning = ref.read(autoplayLearningProvider);

  @override
  void initState() {
    super.initState();
    _learning?.analysis.refreshProgress();
  }

  Future<void> _reset() async {
    final sure = await confirmSetting(
      context,
      title: tr('Reset recommendation learning?'),
      message: [
        tr(
          'Autoplay forgets what it learned from your listening and skips. '
          "This can't be undone.",
        ),
      ],
      confirm: tr('Reset'),
    );
    if (sure) await _learning?.reset();
  }

  Future<void> _clear() async {
    final sure = await confirmSetting(
      context,
      title: tr('Clear song analysis?'),
      message: [
        tr(
          'Autoplay forgets how your songs sound. While song analysis is on, '
          'your Library is analyzed again.',
        ),
      ],
      confirm: tr('Clear'),
    );
    if (sure) await _learning?.analysis.clear();
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(playbackOptionsProvider);
    final change = ref.read(playbackOptionsProvider.notifier).change;
    final learning = _learning;
    final android = defaultTargetPlatform == TargetPlatform.android;
    return SettingsGroup(
      children: [
        SettingsSwitchItem(
          title: tr('Autoplay from your Library'),
          subtitle: tr(
            'Continue with related songs from your Library when the queue '
            'ends.',
          ),
          value: options.autoplay,
          onChanged: (value) =>
              change((options) => options.copyWith(autoplay: value)),
        ),
        SettingsSliderRow(
          title: tr('Autoplay randomness'),
          value: options.autoplayRandomness,
          valueLabel: (value) => '${(value * 100).round()}%',
          min: 0,
          max: 1,
          divisions: 20,
          lowLabel: tr('Least recent'),
          highLabel: tr('More random'),
          description: tr(
            'Lower values favor related songs that have not played or been '
            'suggested recently. Higher values broaden the mix. Works '
            'with or without personalized autoplay.',
          ),
          onChanged: (value) =>
              change((options) => options.copyWith(autoplayRandomness: value)),
        ),
        SettingsSwitchItem(
          title: tr('Personalized autoplay'),
          subtitle: tr(
            'Learn from songs you listen to and skip, privately on this '
            'device. Turning this off stops preference learning. Song '
            'analysis and repeat prevention still work.',
          ),
          value: options.autoplayLearning,
          onChanged: (value) =>
              change((options) => options.copyWith(autoplayLearning: value)),
        ),
        if (learning != null)
          ValueListenableBuilder(
            valueListenable: learning.ranker.evaluation,
            builder: (context, evaluation, _) => SettingsItem(
              title: tr('Reset recommendation learning'),
              subtitle: learningSummary(evaluation),
              onTap: _reset,
            ),
          ),
        if (android) ...[
          SettingsSwitchItem(
            title: tr('Song analysis'),
            subtitle: tr(
              'Learn how each Library song sounds, privately on this device, '
              'so Autoplay picks songs that sound like what you play and '
              'flow into each other.',
            ),
            value: options.songAnalysis,
            onChanged: (value) =>
                change((options) => options.copyWith(songAnalysis: value)),
          ),
          SettingsReveal(
            visible: options.songAnalysis,
            child: SettingsSwitchItem(
              title: tr('Only while charging'),
              subtitle: tr(
                'Analyze the Library only while this phone charges. The song '
                'playing is analyzed either way.',
              ),
              value: options.songAnalysisOnlyWhileCharging,
              onChanged: (value) => change(
                (options) =>
                    options.copyWith(songAnalysisOnlyWhileCharging: value),
              ),
            ),
          ),
          if (learning != null)
            ValueListenableBuilder(
              valueListenable: learning.analysis.progress,
              builder: (context, progress, _) =>
                  progress == null ||
                      (!options.songAnalysis && progress.completed == 0)
                  ? const SizedBox.shrink()
                  : SettingsItem(
                      title: tr('Clear song analysis'),
                      subtitle: analysisSummary(progress),
                      footer: _AnalysisBar(progress),
                      onTap: progress.completed > 0 ? _clear : null,
                    ),
            ),
        ],
      ],
    );
  }
}

/// How much of the library was listened to.
class _AnalysisBar extends StatelessWidget {
  const _AnalysisBar(this.progress);

  final SongAnalysisProgress progress;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 2),
    child: ExcludeSemantics(
      child: LinearProgressIndicator(
        value: progress.total == 0 ? 0 : progress.completed / progress.total,
        minHeight: 4,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

/// How far the ranking has learned the listener, and whether that ranks
/// their latest songs better than the standard one.
String? learningSummary(AutoplayRankEvaluation? evaluation) {
  if (evaluation == null) return null;
  final starting = evaluation.starting, learned = evaluation.learned;
  if (evaluation.tested == 0) {
    return tr(
      'Ranking tunes to you after {minimum} Autoplay songs ({count} so far)',
      {'minimum': autoplayRankerMinimum, 'count': evaluation.outcomes},
    );
  }
  if (starting == null || learned == null) {
    return tr(
      'Standard ranking until you both keep and skip recent Autoplay songs',
    );
  }
  final ours = (learned * 100).round(), standard = (starting * 100).round();
  return tr(
    evaluation.learnedWins
        ? 'Tuned to you: {learned}% accurate on your latest songs (standard '
              '{starting}%)'
        : 'Standard ranking: tuning was not more accurate on your latest '
              'songs ({learned}% vs {starting}%)',
    {'learned': ours, 'starting': standard},
  );
}

String analysisSummary(SongAnalysisProgress progress) => tr(
  progress.skipped > 0
      ? '{analyzed} of {total} songs analyzed; {skipped} skipped (missing, '
            'unreadable or silent)'
      : '{analyzed} of {total} songs analyzed',
  {
    'analyzed': progress.analyzed,
    'total': progress.total,
    'skipped': progress.skipped,
  },
);
