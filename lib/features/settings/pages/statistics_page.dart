import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/format.dart';
import '../../../core/theme/app_look.dart';
import '../../../core/tr.dart';
import '../../../core/widgets/artwork.dart';
import '../../../core/widgets/pill_button.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/page_sheet.dart';
import '../../../third_party/mornye/rewind/rewind_card.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/mornye/smart_playlist.dart';
import '../../../third_party/spotiflac/mornye_chrome.dart';
import '../../library/collection_actions.dart';
import '../listening.dart';
import '../settings_actions.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';
import '../statistics/listening_touch_page.dart';

String _plays(int count) => tr(
  '{count, plural, =1{1 play} other{{shown} plays}}',
  {'count': count, 'shown': formatCount(count)},
);

/// What was played most, over the last week, month or a year.
class StatisticsPage extends ConsumerStatefulWidget {
  const StatisticsPage({super.key});

  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends ConsumerState<StatisticsPage> {
  ListeningWindow _window = (period: ListeningPeriod.week, back: 0);

  /// The last period read, which stays until the next one is.
  ListeningSummary? _shown;
  int? _bar;
  bool _allSongs = false;

  void _go(ListeningWindow window) {
    HapticFeedback.selectionClick();
    setState(() {
      _window = window;
      _bar = null;
      _allSongs = false;
    });
  }

  void _openArtist(String name, String? artPath) {
    // The artist's page is one of the app's own, under this sheet.
    MornyePageSheetScope.maybeOf(context)?.close();
    ref.read(openGroupProvider.notifier).open((
      group: TrackGroup.artist,
      name: name,
      artPath: artPath,
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (context.isMaterialLook) return const ListeningTouchPage();
    final recording = ref.watch(
      settingsProvider.select((s) => s.recordListening),
    );
    final read = ref.watch(listeningSummaryProvider(_window));
    final summary = _shown = read.value ?? (read.hasError ? null : _shown);
    return SettingsPageFrame(
      title: tr('Listening statistics'),
      children: [
        SettingsGroup(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          children: [
            SettingsSwitchItem(
              title: tr('Record listening'),
              subtitle: tr(
                'Kept only on this device. Home’s suggestions are made '
                'from it too.',
              ),
              value: recording,
              onChanged: ref.read(settingsProvider.notifier).setRecordListening,
            ),
          ],
        ),
        ListeningRewindStrip(
          heading: SettingsSectionHeader(tr('Rewind')),
          margin: EdgeInsets.symmetric(horizontal: 16),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: MornyeSegmentedControl(
            labels: [for (final period in ListeningPeriod.values) period.label],
            selectedIndex: _window.period.index,
            onChanged: (index) =>
                _go((period: ListeningPeriod.values[index], back: 0)),
          ),
        ),
        if (summary != null)
          ..._summary(context, summary, recording)
        else if (read.hasError)
          SettingsInfoCard(
            icon: CupertinoIcons.exclamationmark_circle,
            tone: SettingsInfoTone.error,
            title: tr('Couldn’t read the statistics'),
            message: tr('Your history is still there.'),
            action: PillButton(
              label: tr('Try again'),
              onTap: () => ref.invalidate(listeningSummaryProvider(_window)),
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 64),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        const SizedBox(height: 20),
        const SettingsGroup(dividerIndent: 52, children: [ClearHistoryItem()]),
      ],
    );
  }

  List<Widget> _summary(
    BuildContext context,
    ListeningSummary summary,
    bool recording,
  ) {
    final nothingEver = summary.total == 0 && !summary.hasEarlier;
    if (nothingEver && _window.back == 0) {
      return [
        _Nothing(
          title: recording ? tr('Nothing played yet') : tr('Recording is off'),
          message: recording
              ? tr('Play a song and today gets its first bar.')
              : tr('Turn it on and what you play from now on shows up here.'),
        ),
      ];
    }
    final songs = _allSongs
        ? summary.songs.take(50).toList()
        : summary.songs.take(5).toList();
    return [
      SettingsGroup(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        children: [
          _Activity(
            summary: summary,
            window: _window,
            selected: _bar,
            onSelected: (bar) {
              HapticFeedback.selectionClick();
              setState(() => _bar = bar == _bar ? null : bar);
            },
            onEarlier: summary.hasEarlier
                ? () => _go((period: _window.period, back: _window.back + 1))
                : null,
            onLater: _window.back > 0
                ? () => _go((period: _window.period, back: _window.back - 1))
                : null,
          ),
        ],
      ),
      if (!recording)
        SettingsInfoCard(
          message: tr(
            'Recording is off, so what you play now isn’t added here.',
          ),
        ),
      if (summary.artists.isNotEmpty) ...[
        SettingsSectionHeader(tr('Top artists')),
        _TopArtists(
          artists: summary.artists.take(10).toList(),
          onOpen: _openArtist,
        ),
      ],
      if (songs.isNotEmpty) ...[
        SettingsSectionHeader(tr('Top songs')),
        SettingsGroup(
          dividerIndent: 76,
          children: [
            for (final (index, (:track, :plays)) in songs.indexed)
              SettingsItem(
                leading: Artwork(path: track.artPath, size: 48, radius: 8),
                title: track.title,
                subtitle: '${track.displayArtist} · ${_plays(plays)}',
                showChevron: false,
                onTap: () => ref.read(audioHandlerProvider).playTracks([
                  for (final song in summary.songs.take(50)) song.track,
                ], initialIndex: index),
              ),
            if (!_allSongs && summary.songs.length > 5)
              SettingsItem(
                title: tr('Show all'),
                titleColor: Theme.of(context).colorScheme.primary,
                showChevron: false,
                onTap: () => setState(() => _allSongs = true),
              ),
          ],
        ),
      ],
    ];
  }
}

/// The figure of the period, or of the bar tapped, over a bar for each part.
class _Activity extends StatelessWidget {
  const _Activity({
    required this.summary,
    required this.window,
    required this.selected,
    required this.onSelected,
    required this.onEarlier,
    required this.onLater,
  });

  final ListeningSummary summary;
  final ListeningWindow window;
  final int? selected;
  final ValueChanged<int> onSelected;
  final VoidCallback? onEarlier;
  final VoidCallback? onLater;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = MaterialLocalizations.of(context);
    final year = window.period == ListeningPeriod.year;
    final edges = summary.edges;
    // Without its year: the period or the year above says that.
    String month(DateTime at) => words.formatMonthYear(at).split(' ').first;
    String part(int index) =>
        year ? month(edges[index]) : words.formatMediumDate(edges[index]);
    final span = year
        ? '${edges.first.year}'
        : '${words.formatShortMonthDay(edges.first)} – '
              '${words.formatShortMonthDay(edges[edges.length - 2])}';
    final chosen = selected;
    final count = chosen == null ? summary.total : summary.plays[chosen];
    final songs = summary.songs.length;
    final days = summary.activeDays;
    final peak = summary.plays.reduce(math.max);
    final still = MediaQuery.disableAnimationsOf(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Seven days and twelve months all have room for a letter; of thirty
    // days every seventh is named.
    String tick(int index) => switch (window.period) {
      ListeningPeriod.week =>
        words.narrowWeekdays[edges[index].weekday % DateTime.daysPerWeek],
      ListeningPeriod.month =>
        (edges.length - 2 - index) % 7 == 0 ? '${edges[index].day}' : '',
      ListeningPeriod.year => month(edges[index]).characters.first,
    };
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(chosen == null ? span : part(chosen), style: quiet),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _plays(count),
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Text(
                      tr('{songs} · {days} with music', {
                        'songs': songCount(songs),
                        'days': smartRuleDays(days),
                      }),
                      style: quiet,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Earlier'),
                icon: const LookIcon(CupertinoIcons.chevron_back, size: 20),
                onPressed: onEarlier,
              ),
              IconButton(
                tooltip: tr('Later'),
                icon: const LookIcon(CupertinoIcons.chevron_forward, size: 20),
                onPressed: onLater,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (index, plays) in summary.plays.indexed)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: index == chosen,
                      label: '${part(index)}: ${_plays(plays)}',
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onSelected(index),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 120,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: TweenAnimationBuilder<double>(
                                  // A bar grows from the floor, and from its
                                  // height in the period shown before.
                                  tween: Tween(
                                    begin: 0,
                                    end: peak == 0 ? 0 : plays / peak,
                                  ),
                                  duration: still
                                      ? Duration.zero
                                      : const Duration(milliseconds: 450),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, share, _) => Container(
                                    width: year
                                        ? 16
                                        : window.period == ListeningPeriod.week
                                        ? 24
                                        : 6,
                                    height: math.max(4, 120 * share),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      color: plays == 0
                                          ? theme.colorScheme.onSurface
                                                .withValues(alpha: .1)
                                          : theme.colorScheme.primary
                                                .withValues(
                                                  alpha:
                                                      chosen == null ||
                                                          chosen == index
                                                      ? 1
                                                      : .35,
                                                ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            // The dates of a month are wider than their bars.
                            SizedBox(
                              height: MediaQuery.textScalerOf(context)
                                  .scale(16),
                              child: OverflowBox(
                                maxWidth: 40,
                                child: Text(
                                  tick(index),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  style: quiet?.copyWith(fontSize: 11),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The artists in a row that scrolls sideways, the first the largest.
class _TopArtists extends StatelessWidget {
  const _TopArtists({required this.artists, required this.onOpen});

  final List<({String name, int plays, String? artPath})> artists;
  final void Function(String name, String? artPath) onOpen;

  static const _largest = 112.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, artist) in artists.indexed)
            Padding(
              padding: EdgeInsetsDirectional.only(start: index == 0 ? 0 : 12),
              child: Semantics(
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => onOpen(artist.name, artist.artPath),
                  child: SizedBox(
                    width: math.max(80, _largest - index * 13),
                    child: Column(
                      children: [
                        SizedBox(
                          height: _largest,
                          child: Center(
                            child: Builder(
                              builder: (context) {
                                final size = math.max(
                                  60.0,
                                  _largest - index * 13,
                                );
                                return ExcludeSemantics(
                                  child: Artwork(
                                    path: artist.artPath,
                                    size: size,
                                    radius: size / 2,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          artist.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          _plays(artist.plays),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 56, 40, 40),
      child: Column(
        children: [
          LookIcon(
            CupertinoIcons.chart_bar,
            size: 44,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: .6),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
