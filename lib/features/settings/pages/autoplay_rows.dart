// Parts from Mornye. See lib/third_party/mornye/LICENSE. Changed for NocTune:
// built from NocTune's settings rows and dialogs.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../third_party/mornye/autoplay_ranker.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/mornye/song_analysis.dart';
import '../../playback/autoplay_learning.dart';
import '../../playback/playback_options.dart';
import '../settings_actions.dart';

/// What autoplay may learn, how far it is, and ways to make it forget.
class AutoplayLearningRows extends ConsumerStatefulWidget {
  const AutoplayLearningRows({super.key});

  @override
  ConsumerState<AutoplayLearningRows> createState() =>
      _AutoplayLearningRowsState();
}

class _AutoplayLearningRowsState extends ConsumerState<AutoplayLearningRows> {
  late final AutoplayLearning? _learning = ref.read(autoplayLearningProvider);

  @override
  void initState() {
    super.initState();
    _learning?.analysis.refreshProgress();
  }

  Future<void> _reset() async {
    final sure = await confirmSetting(
      context,
      title: 'Reset recommendation learning?',
      message: const [
        'Autoplay forgets what it learned from your listening and skips. '
            "This can't be undone.",
      ],
      confirm: 'Reset',
    );
    if (sure) await _learning?.reset();
  }

  Future<void> _clear() async {
    final sure = await confirmSetting(
      context,
      title: 'Clear song analysis?',
      message: const [
        'Autoplay forgets how your songs sound. While song analysis is on, '
            'your library is analysed again.',
      ],
      confirm: 'Clear',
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
          title: 'Personalised autoplay',
          subtitle:
              'Learn from what you play and skip, only on this phone. Needs '
              'listening history to be on.',
          value: options.autoplayLearning,
          onChanged: (value) =>
              change((options) => options.copyWith(autoplayLearning: value)),
        ),
        if (learning != null)
          ValueListenableBuilder(
            valueListenable: learning.ranker.evaluation,
            builder: (context, evaluation, _) => SettingsItem(
              title: 'Reset recommendation learning',
              subtitle: learningSummary(evaluation),
              onTap: _reset,
            ),
          ),
        if (android) ...[
          SettingsSwitchItem(
            title: 'Song analysis',
            subtitle:
                'Learn how songs sound, on this phone, for smoother picks',
            value: options.songAnalysis,
            onChanged: (value) =>
                change((options) => options.copyWith(songAnalysis: value)),
          ),
          if (options.songAnalysis)
            SettingsSwitchItem(
              title: 'Only while charging',
              subtitle:
                  'Analyse the library only while charging. The song that is '
                  'playing is analysed either way.',
              value: options.songAnalysisOnlyWhileCharging,
              onChanged: (value) => change(
                (options) =>
                    options.copyWith(songAnalysisOnlyWhileCharging: value),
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
                      title: 'Clear song analysis',
                      subtitle: analysisSummary(progress),
                      onTap: progress.completed > 0 ? _clear : null,
                    ),
            ),
        ],
      ],
    );
  }
}

/// How far the ranking has learned the listener, and whether that ranks
/// their latest songs better than the standard one.
String? learningSummary(AutoplayRankEvaluation? evaluation) {
  if (evaluation == null) return null;
  final starting = evaluation.starting, learned = evaluation.learned;
  if (evaluation.tested == 0) {
    return 'Ranking adapts to you after $autoplayRankerMinimum autoplay songs '
        '(${evaluation.outcomes} so far)';
  }
  if (starting == null || learned == null) {
    return 'Standard ranking until you both keep and skip recent autoplay '
        'songs';
  }
  final ours = (learned * 100).round(), standard = (starting * 100).round();
  return evaluation.learnedWins
      ? 'Adapted to you: $ours% accurate on your latest songs '
            '(standard $standard%)'
      : 'Standard ranking: adapting was not more accurate on your latest '
            'songs ($ours% vs $standard%)';
}

String analysisSummary(SongAnalysisProgress progress) =>
    '${progress.analyzed} of ${progress.total} songs analysed'
    '${progress.skipped > 0 ? '; ${progress.skipped} skipped (missing, '
              'unreadable or silent)' : ''}';
