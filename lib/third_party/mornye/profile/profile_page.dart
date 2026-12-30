// From Mornye (lib/screens/settings/profile_settings_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's glass look, with NocTune's library, player and pages.

import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../app/providers.dart';
import '../../../core/format.dart';
import '../../../core/tr.dart';
import '../../../core/widgets/artwork.dart';
import '../../../data/models/track.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../features/extensions/extension_models.dart';
import '../../../features/home/taste_artists_shelf.dart'
    show playOnlineExtensionTrack;
import '../../../features/library/playlist_dialogs.dart';
import '../../../features/profile/profile_avatar.dart';
import '../../../features/profile/profile_overview_provider.dart';
import '../../../features/profile/user_profile.dart';
import '../../../features/settings/pages/statistics_page.dart';
import '../../../features/settings/settings_controller.dart';
import '../../../features/settings/settings_page_frame.dart';
import '../action_button.dart';
import '../material/look_icon.dart';
import '../now_playing_indicator.dart';
import '../page_sheet.dart';
import '../rewind/rewind_history.dart';
import '../settings_rows.dart';
import 'profile_edit_page.dart';
import 'profile_overview.dart';
import 'profile_share_screen.dart';
import 'profile_words.dart';

/// The listener's profile: who they are, what is playing, and what the
/// listening record and the Library say about their taste. The name and
/// photo are changed on [ProfileEditPage].
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);
    final recording = ref.watch(
      settingsProvider.select((s) => s.recordListening),
    );
    final overview = recording ? ref.watch(profileOverviewProvider) : null;
    final data = overview?.value;
    final heard = data != null && !data.allTime.isEmpty;
    return SettingsPageFrame(
      title: tr('Profile'),
      children: [
        _Header(
          profile: profile,
          overview: heard ? data : null,
          traits: heard
              ? ref.watch(profileTraitsProvider).value ?? const []
              : const [],
        ),
        const _NowPlaying(),
        if (!recording)
          SettingsInfoCard(
            icon: Icons.insights_outlined,
            message: tr(
              'Record listening is off, so your listening is not shown here.',
            ),
          )
        else if (data == null)
          overview!.hasError
              ? SettingsInfoCard(
                  icon: CupertinoIcons.exclamationmark_circle,
                  tone: SettingsInfoTone.error,
                  message: tr('Could not load listening statistics'),
                )
              : const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CupertinoActivityIndicator()),
                )
        else if (!heard)
          SettingsInfoCard(
            icon: Icons.insights_outlined,
            message: tr(
              'Play music with the built-in player to start your listening '
              'recap. Earlier listening cannot be recovered.',
            ),
          )
        else
          _FadeIn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _listening(context, ref, data),
            ),
          ),
        SettingsSectionHeader(tr('Your collection')),
        const _Collection(),
        const SizedBox(height: 16),
        SettingsGroup(
          children: [
            SettingsItem(
              title: tr('Listening statistics'),
              onTap: () => openSettingsPage(context, const StatisticsPage()),
            ),
            if (heard)
              SettingsItem(
                title: tr('Share profile'),
                onTap: () => openProfileShare(
                  context,
                  profile: profile,
                  overview: data,
                  rhythm: ref.read(profileRhythmProvider).value,
                ),
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _listening(
    BuildContext context,
    WidgetRef ref,
    ProfileOverview data,
  ) {
    final all = data.allTime;
    final summary = data.summary;
    final artistArtwork = summary.artistArtwork;
    return [
      SettingsSectionHeader(tr('All time')),
      _StatGrid(
        stats: [
          (profileDuration(summary.milliseconds), tr('Listening time')),
          (_count(summary.tracks.length), tr('Songs played')),
          (_count(all.topArtists.length), tr('Artists played')),
          (_days(all.activeDays), tr('Listening days')),
          (_days(data.habits.currentStreak), tr('Current streak')),
          (_days(all.longestStreak), tr('Longest streak')),
        ],
      ),
      SettingsSectionHeader(tr('Last 30 days')),
      _RecentCard(month: data.month, days: data.habits.recent),
      if (data.habits.months.where((time) => time > 0).length > 1) ...[
        SettingsSectionHeader(tr('Last 12 months')),
        _MonthsCard(months: data.habits.months),
      ],
      _TraitsSection(overview: data),
      SettingsSectionHeader(tr('Music taste')),
      _TasteCard(overview: data),
      if (data.sound.decades.isNotEmpty) ...[
        SettingsSectionHeader(tr('Decades')),
        _DecadesCard(sound: data.sound),
      ],
      if (data.sound.qualityMilliseconds > 0) ...[
        SettingsSectionHeader(tr('Sound quality')),
        _SoundCard(sound: data.sound),
      ],
      SettingsSectionHeader(tr('Listening habits')),
      _HabitsCard(overview: data),
      const _TimeOfDaySection(),
      if (all.topArtists.isNotEmpty) ...[
        SettingsSectionHeader(tr('Top artists')),
        _Shelf(
          round: true,
          tiles: [
            for (final artist in all.topArtists.take(_Shelf.most))
              (
                artwork: artistArtwork[artist.key],
                title: artist.key,
                detail: profileDuration(artist.value),
                onTap: () => _openGroup(
                  context,
                  ref,
                  TrackGroup.artist,
                  artist.key,
                  artistArtwork[artist.key],
                ),
              ),
          ],
        ),
        if (all.topArtists.length >= 3)
          _Inset(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Builder(
                builder: (context) => Text(
                  tr(
                    '{count, plural, =1{Half of your listening goes to 1 artist.} other{Half of your listening goes to {count} artists.}}',
                    {'count': profileArtistsForHalf(all.topArtists)},
                  ),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
      ],
      if (all.topAlbums.isNotEmpty) ...[
        SettingsSectionHeader(tr('Top albums')),
        _Shelf(
          tiles: [
            for (final album in all.topAlbums.take(_Shelf.most))
              (
                artwork: album.artwork,
                title: album.album,
                detail: album.artist.trim().isEmpty
                    ? profileDuration(album.milliseconds)
                    : album.artist,
                onTap: () => _openGroup(
                  context,
                  ref,
                  TrackGroup.album,
                  album.album,
                  album.artwork,
                ),
              ),
          ],
        ),
      ],
      SettingsSectionHeader(tr('Top songs')),
      _TopSongs(songs: summary.tracks.take(5).toList()),
    ];
  }
}

/// The page of a group is one of the app's own, under this sheet.
void _openGroup(
  BuildContext context,
  WidgetRef ref,
  TrackGroup group,
  String name,
  String? artPath,
) {
  MornyePageSheetScope.maybeOf(context)?.close();
  ref.read(openGroupProvider.notifier).open((
    group: group,
    name: name,
    artPath: artPath,
  ));
}

/// The songs played longest: they play in this order, and can be kept as a
/// playlist.
class _TopSongs extends ConsumerWidget {
  const _TopSongs({required this.songs});

  final List<ListeningTotal> songs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = {
      for (final track in ref.watch(allTracksProvider).value ?? const <Track>[])
        track.id: track,
    };
    final tracks = [for (final song in songs) ?library[song.track.key]];
    final theme = Theme.of(context);
    void play([int index = 0]) =>
        ref.read(audioHandlerProvider).playTracks(tracks, initialIndex: index);
    final streamed = [
      for (final song in songs)
        if (song.track.online case final place?)
          ExtensionTrackResult.fromMap({
            'id': place.substring(place.indexOf('|') + 1),
            'title': song.track.title,
            'artist': song.track.artist,
            'album': song.track.album,
            'cover_url': song.track.artwork ?? '',
            'provider_id': place.split('|').first,
            'provider_name': place.split('|').first,
          }),
    ];
    void stream(ExtensionTrackResult song) =>
        playOnlineExtensionTrack(context, ref, song, queue: streamed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Inset(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                MornyeActionButton(
                  kind: MornyeActionKind.glass,
                  icon: CupertinoIcons.play_fill,
                  label: tr('Play'),
                  onPressed: tracks.isNotEmpty
                      ? play
                      : streamed.isNotEmpty
                      ? () => stream(streamed.first)
                      : null,
                ),
                MornyeActionButton(
                  kind: MornyeActionKind.glass,
                  icon: CupertinoIcons.text_badge_plus,
                  label: tr('Save as playlist'),
                  onPressed: tracks.isEmpty
                      ? null
                      : () => showAddTracksToPlaylist(context, ref, tracks),
                ),
              ],
            ),
          ),
        ),
        SettingsGroup(
          dividerIndent: 76,
          children: [
            for (final total in songs)
              SettingsItem(
                leading: _Cover(artwork: total.track.artwork, size: 48),
                title: total.track.title,
                subtitle: [
                  total.track.artist.trim().isEmpty
                      ? tr('Unknown artist')
                      : total.track.artist,
                  if (total.plays > 0)
                    tr('{plays, plural, =1{1 play} other{{plays} plays}}', {
                      'plays': total.plays,
                    }),
                ].join(' · '),
                trailing: Text(
                  profileDuration(total.milliseconds),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                onTap: switch (total.track.online) {
                  final place? => () => stream(
                    streamed.firstWhere(
                      (song) => '${song.providerId}|${song.id}' == place,
                    ),
                  ),
                  null => switch (tracks.indexWhere(
                    (track) => track.id == total.track.key,
                  )) {
                    -1 => null,
                    final index => () => play(index),
                  },
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// What was read while the page is already up comes in softly.
class _FadeIn extends StatelessWidget {
  const _FadeIn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 250),
    curve: Curves.easeOut,
    builder: (context, value, child) => Opacity(opacity: value, child: child),
    child: child,
  );
}

String _count(int value) =>
    NumberFormat.decimalPattern(appLanguage).format(value);

String _days(int count) =>
    tr('{count, plural, =1{1 day} other{{count} days}}', {'count': count});

/// The side inset [SettingsGroup] gives itself, for content outside one.
class _Inset extends StatelessWidget {
  const _Inset({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: child,
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.profile,
    required this.overview,
    this.traits = const [],
  });

  final UserProfile profile;

  /// Null while nothing was heard or the record is not shown.
  final ProfileOverview? overview;

  /// The listener type, most marked first, for a short line under the name.
  final List<ProfileTraitFact> traits;

  /// One line for the taste: the leading genre when it takes half of the
  /// listening, a mix otherwise.
  String? _taste(BuildContext context) {
    final overview = this.overview;
    if (overview == null || overview.genres.isEmpty) return null;
    final names = [for (final genre in overview.genres.take(3)) genre.name];
    final leads =
        overview.genres.first.milliseconds * 2 >= overview.genreMilliseconds;
    if (names.length == 1) return tr('Mostly {genre}', {'genre': names.first});
    return leads
        ? tr('Mostly {genre}, with {others}', {
            'genre': names.first,
            'others': names.skip(1).join(', '),
          })
        : tr('A mix of {genres}', {'genres': names.join(', ')});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final name = profile.name.trim();
    final taste = _taste(context);
    final since = overview?.since;
    final type = profileTraitLine(traits);
    return _Inset(
      child: Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Column(
          children: [
            ProfileAvatar(
              name: profile.name,
              photoPath: profile.photoPath,
              size: 112,
            ),
            const SizedBox(height: 16),
            Text(
              name.isEmpty ? tr('Set up your profile') : name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            // What was heard is read while the page is already up.
            SettingsReveal(
              visible: type != null,
              child: type == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          LookIcon(
                            profileTraitIcon(traits.first.trait),
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              type,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            SettingsReveal(
              visible: taste != null || since != null,
              child: taste == null && since == null
                  ? const SizedBox.shrink()
                  : Column(
                      // The slot starts at the side; the lines are centered.
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (taste != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            taste,
                            textAlign: TextAlign.center,
                            style: muted,
                          ),
                        ],
                        if (since != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            tr('Listening since {date}', {
                              'date': DateFormat.yMMMM(dateLanguage)
                                  .format(since),
                            }),
                            textAlign: TextAlign.center,
                            style: muted,
                          ),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            MornyeActionButton(
              kind: MornyeActionKind.glass,
              icon: CupertinoIcons.pencil,
              label: tr('Edit profile'),
              onPressed: () =>
                  openSettingsPage(context, const ProfileEditPage()),
            ),
          ],
        ),
      ),
    );
  }
}

/// The song in the player, when there is one, with how far it has played.
class _NowPlaying extends ConsumerWidget {
  const _NowPlaying();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentMediaItemProvider).value;
    if (item == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final artist = item.artist?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(tr('Now playing')),
        SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _Cover(
                        artwork: switch (item.artUri) {
                          final uri? when uri.isScheme('file') =>
                            uri.toFilePath(),
                          final uri => uri?.toString(),
                        },
                        size: 56,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              artist.isEmpty ? tr('Unknown Artist') : artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      NowPlayingIndicator(
                        playing: ref.watch(
                          playbackStateProvider.select(
                            (s) => s.value?.playing ?? false,
                          ),
                        ),
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _NowPlayingProgress(duration: item.duration),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The played time, a bar and the song's length, following every position
/// tick while the page shows.
class _NowPlayingProgress extends ConsumerWidget {
  const _NowPlayingProgress({required this.duration});

  final Duration? duration;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final length = duration ?? Duration.zero;
    // Only the bar follows subsecond ticks. The labels and their spoken
    // description change together when the clock advances.
    final visible = TickerMode.valuesOf(context).enabled;
    int seconds(AsyncValue<Duration> at) {
      final position = at.value ?? Duration.zero;
      return length > Duration.zero && position > length
          ? length.inSeconds
          : position.inSeconds;
    }

    final elapsed = formatDuration(
      Duration(
        seconds: visible
            ? ref.watch(playbackPositionProvider.select(seconds))
            : seconds(ref.read(playbackPositionProvider)),
      ),
    );
    final total = length > Duration.zero ? formatDuration(length) : '';
    final style = theme.textTheme.labelMedium?.copyWith(
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // Playback progress runs left to right in right-to-left layouts too.
    return Semantics(
      label: total.isEmpty
          ? elapsed
          : tr('{position} of {duration}', {
              'position': elapsed,
              'duration': total,
            }),
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (length > Duration.zero)
                  Consumer(
                    builder: (context, ref, _) {
                      final position =
                          (visible
                                  ? ref.watch(playbackPositionProvider)
                                  : ref.read(playbackPositionProvider))
                              .value ??
                          Duration.zero;
                      return LinearProgressIndicator(
                        value: (position.inMilliseconds / length.inMilliseconds)
                            .clamp(0.0, 1.0),
                        minHeight: 4,
                        color: colors.primary,
                        backgroundColor: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(2),
                      );
                    },
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(elapsed, style: style),
                    const Spacer(),
                    if (total.isNotEmpty) Text(total, style: style),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.artwork, required this.size, this.round = false});

  final String? artwork;
  final double size;

  /// The artist shape instead of a cover's rounded square.
  final bool round;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: artwork == null
          ? ClipRRect(
              borderRadius: BorderRadius.circular(
                round
                    ? size / 2
                    : size >= 64
                    ? 12
                    : 8,
              ),
              child: ColoredBox(
                color: colors.surfaceContainerHighest,
                child: SizedBox.square(
                  dimension: size,
                  child: LookIcon(
                    round ? CupertinoIcons.person : CupertinoIcons.music_note,
                    size: size * 0.45,
                  ),
                ),
              ),
            )
          : Artwork(
              path: artwork,
              size: size,
              radius: round
                  ? size / 2
                  : size >= 64
                  ? 12
                  : 8,
            ),
    );
  }
}

/// Figures with a label each, on one surface: three to a row where there is
/// room, two on a phone.
class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.stats});

  final List<(String, String)> stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cell((String, String) stat) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stat.$1,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          stat.$2,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 460 ? 3 : 2;
              return Column(
                children: [
                  for (var row = 0; row < stats.length; row += columns) ...[
                    if (row > 0) const SizedBox(height: 20),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = row; i < row + columns; i++) ...[
                          if (i > row) const SizedBox(width: 16),
                          Expanded(
                            child: i < stats.length
                                ? cell(stats[i])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Bars that share one scale, the tallest at full height. A value of zero
/// keeps a stub, so every position on the axis shows.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.values,
    required this.height,
    required this.gap,
    this.labels,
  });

  final List<int> values;
  final double height;
  final double gap;

  /// One label under each bar.
  final List<String>? labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final peak = values.fold(0, math.max);
    final radius = Radius.circular(gap >= 6 ? 4 : 2);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (index, value) in values.indexed) ...[
          if (index > 0) SizedBox(width: gap),
          Expanded(
            child: Column(
              children: [
                SizedBox(
                  height: height,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionallySizedBox(
                      widthFactor: 1,
                      heightFactor: value <= 0 || peak <= 0
                          ? 2 / height
                          : math.max(value / peak, 3 / height),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          // The busiest stands out, as on the statistics
                          // page.
                          color: value <= 0
                              ? colors.surfaceContainerHighest
                              : value == peak
                              ? colors.primary
                              : colors.secondary,
                          borderRadius: BorderRadius.vertical(top: radius),
                        ),
                      ),
                    ),
                  ),
                ),
                if (labels != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    labels![index],
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    softWrap: false,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// What stands under a row of bars, from its start to its end. Its room is
/// the bars', so very large text grows only a little here.
class _Axis extends StatelessWidget {
  const _Axis({required this.labels});

  final List<String> labels;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.2,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final label in labels)
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// A label with its value at the trailing end.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      // The label keeps its own width, up to half the row; the value takes
      // the rest and ends at the row's end.
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The last thirty days: the time, how it compares with the thirty before,
/// a bar per day, and the artists first heard in them.
class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.month, required this.days});

  final ListeningRewind month;
  final List<int> days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final change = month.changePercent;
    final format = DateFormat.MMMd(dateLanguage);
    final today = DateTime.now();
    final first = DateTime(
      today.year,
      today.month,
      today.day - days.length + 1,
    );
    final found = month.newArtists;
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                profileDuration(month.summary.milliseconds),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (change != null) ...[
                const SizedBox(height: 2),
                Text(
                  change > 0
                      ? tr('{percent}% more than the period before', {
                          'percent': change,
                        })
                      : change < 0
                      ? tr('{percent}% less than the period before', {
                          'percent': -change,
                        })
                      : tr('About the same as the period before'),
                  style: muted,
                ),
              ],
              const SizedBox(height: 16),
              Semantics(
                label: tr('Listening time on each of the last 30 days'),
                child: ExcludeSemantics(
                  child: _Bars(values: days, height: 56, gap: 3),
                ),
              ),
              const SizedBox(height: 6),
              _Axis(
                labels: [
                  for (final day in [first, today]) format.format(day),
                ],
              ),
              if (found.isNotEmpty) ...[
                const SizedBox(height: 10),
                _Fact(
                  label: tr('New discoveries'),
                  value: [
                    ...found.take(3),
                    if (found.length > 3) '+${found.length - 3}',
                  ].join(', '),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The genres the listening time goes to, as shares of the time whose genre
/// is known, each in a color of its own.
class _TasteCard extends StatelessWidget {
  const _TasteCard({required this.overview});

  final ProfileOverview overview;

  /// Genres with a color of their own; the rest share Other.
  static const shown = 6;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final genres = overview.genres.take(shown).toList();
    final total = overview.genreMilliseconds;
    final other =
        total - genres.fold<int>(0, (sum, genre) => sum + genre.milliseconds);
    final parts = <_Part>[
      for (final (index, genre) in genres.indexed)
        (
          label: genre.name,
          milliseconds: genre.milliseconds,
          color: HiResSongColors.of(context, index),
        ),
      if (other > 0)
        (label: tr('Other'), milliseconds: other, color: colors.outline),
    ];
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: genres.isEmpty
              ? Text(
                  tr('The songs you played have no genre in your Library yet.'),
                  style: muted,
                )
              : _PartsChart(
                  parts: parts,
                  total: total,
                  label: tr('Share of listening time by genre'),
                  note: tr(
                    'Share of your listening time, for songs whose genre your Library knows.',
                  ),
                ),
        ),
      ],
    );
  }
}

/// When the listening happens: time by weekday, the favorite and the
/// biggest day, an ordinary day, and the song replayed most in one day.
class _HabitsCard extends StatelessWidget {
  const _HabitsCard({required this.overview});

  final ProfileOverview overview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = overview.allTime;
    final habits = overview.habits;
    // 1 January 2024 is a Monday.
    DateTime weekday(int index) => DateTime(2024, 1, 1 + index);
    final favorite = all.favoriteWeekday;
    final peak = all.peakDay;
    final replay = all.replay;
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: favorite == null
                    ? null
                    : tr('Listening time by day of the week, most on {day}', {
                        'day': DateFormat.EEEE(dateLanguage)
                            .format(weekday(favorite - 1)),
                      }),
                child: ExcludeSemantics(
                  child: _Bars(
                    values: habits.weekdays,
                    height: 72,
                    gap: 8,
                    labels: [
                      for (var day = 0; day < 7; day++)
                        DateFormat.E(dateLanguage).format(weekday(day)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (favorite != null)
                _Fact(
                  label: tr('Favorite day'),
                  value: DateFormat.EEEE(dateLanguage)
                      .format(weekday(favorite - 1)),
                ),
              if (peak != null)
                _Fact(
                  label: tr('Biggest day'),
                  value:
                      '${DateFormat.yMMMd(dateLanguage).format(peak)} · '
                      '${profileDuration(all.peakDayMilliseconds)}',
                ),
              _Fact(
                label: tr('On a listening day'),
                value: profileDuration(habits.averageMilliseconds),
              ),
              if (replay != null) ...[
                _Fact(
                  label: tr("Couldn't stop playing"),
                  value: replay.track.title,
                ),
                Text(
                  tr('You played it {plays} times on {date}', {
                    'plays': replay.plays,
                    'date': DateFormat.yMMMd(dateLanguage).format(replay.day),
                  }),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

typedef _ShelfTile = ({
  String? artwork,
  String title,
  String detail,
  VoidCallback? onTap,
});

/// Covers side by side with a name and a detail under each: as many of
/// [tiles] as the width holds, three on a phone.
class _Shelf extends StatelessWidget {
  const _Shelf({required this.tiles, this.round = false});

  /// The most a shelf shows, on the widest page.
  static const most = 6;

  final List<_ShelfTile> tiles;
  final bool round;

  static Widget _tappable(VoidCallback? onTap, Widget child) => onTap == null
      ? child
      : Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: child,
          ),
        );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const gap = 12.0;
    return _Inset(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final columns = width >= 760
              ? most
              : width >= 560
              ? 5
              : width >= 420
              ? 4
              : 3;
          final size = math.min((width - gap * (columns - 1)) / columns, 168.0);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, tile) in tiles.take(columns).indexed) ...[
                if (index > 0) const SizedBox(width: gap),
                SizedBox(
                  width: size,
                  child: _tappable(
                    tile.onTap,
                    Column(
                      crossAxisAlignment: round
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: [
                        _Cover(artwork: tile.artwork, size: size, round: round),
                        const SizedBox(height: 8),
                        Text(
                          tile.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: round ? TextAlign.center : TextAlign.start,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          tile.detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: round ? TextAlign.center : TextAlign.start,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// What the listener keeps: the Library and their own collections.
class _Collection extends ConsumerWidget {
  const _Collection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(libraryStatsProvider).value;
    final genres = ref.watch(trackGroupsProvider(TrackGroup.genre)).value;
    final loved = ref.watch(favoritesProvider).value;
    final playlists = ref.watch(playlistsProvider).value;
    String count(int? value) => value == null ? '' : _count(value);
    return _StatGrid(
      stats: [
        (count(stats?.trackCount), tr('Songs')),
        (count(stats?.albumCount), tr('Albums')),
        (count(genres?.length), tr('Genres')),
        (count(loved?.length), tr('Favorites')),
        (count(playlists?.length), tr('Playlists')),
        (count(stats?.artistCount), tr('Artists')),
      ],
    );
  }
}

typedef _Part = ({String label, int milliseconds, Color color});

/// Shares of [total] as one bar of colored parts, then a legend row per
/// part with its time and share.
class _PartsChart extends StatelessWidget {
  const _PartsChart({
    required this.parts,
    required this.total,
    required this.label,
    this.note,
    this.footer = const [],
  });

  final List<_Part> parts;
  final int total;

  /// What the bar shows, for screen readers.
  final String label;
  final String? note;

  /// Shown under the legend.
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final figures = const [FontFeature.tabularFigures()];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: label,
          child: ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: SizedBox(
                height: 14,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, part) in parts.indexed) ...[
                      if (index > 0) const SizedBox(width: 2),
                      Expanded(
                        flex: (part.milliseconds * 1000 / total).round().clamp(
                          1,
                          1000,
                        ),
                        child: ColoredBox(color: part.color),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final part in parts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: part.color,
                    shape: const CircleBorder(),
                  ),
                  child: const SizedBox.square(dimension: 10),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Text(
                    part.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: Text(
                    profileDuration(part.milliseconds),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: figures,
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 52),
                  child: Text(
                    profilePercent(part.milliseconds / total),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: figures,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ...footer,
        if (note != null) ...[
          const SizedBox(height: 10),
          Text(
            note!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// A bar per month of the last twelve and the best of them.
class _MonthsCard extends StatelessWidget {
  const _MonthsCard({required this.months});

  /// Oldest first, this month last.
  final List<int> months;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    DateTime month(int index) =>
        DateTime(today.year, today.month - (months.length - 1 - index));
    var best = 0;
    for (var index = 1; index < months.length; index++) {
      if (months[index] > months[best]) best = index;
    }
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: tr('Listening time in each of the last 12 months'),
                child: ExcludeSemantics(
                  child: _Bars(
                    values: months,
                    height: 72,
                    gap: 6,
                    labels: [
                      for (var index = 0; index < months.length; index++)
                        DateFormat('MMMMM', dateLanguage).format(month(index)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _Fact(
                label: tr('Best month'),
                value:
                    '${DateFormat.yMMMM(dateLanguage).format(month(best))} · '
                    '${profileDuration(months[best])}',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The words the record bears out, each with its reason. Hidden while the
/// record bears none out.
class _TraitsSection extends ConsumerWidget {
  const _TraitsSection({required this.overview});

  final ProfileOverview overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final traits = profileTraits(
      overview,
      rhythm: ref.watch(profileRhythmProvider).value,
    );
    if (traits.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(tr('Listener type')),
        SettingsGroup(
          children: [
            for (final fact in traits)
              SettingsItem(
                title: profileTraitName(fact),
                subtitle: profileTraitBody(fact),
              ),
          ],
        ),
      ],
    );
  }
}

/// Listening time by the decade the songs came out in, and the decade with
/// the most.
class _DecadesCard extends StatelessWidget {
  const _DecadesCard({required this.sound});

  final ProfileSound sound;

  /// The most decades the chart has room for, up to the newest.
  static const most = 8;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final era = sound.era!;
    final last = sound.decades.last.decade;
    final first = math.max(sound.decades.first.decade, last - (most - 1) * 10);
    final times = {
      for (final decade in sound.decades) decade.decade: decade.milliseconds,
    };
    final decades = [for (var d = first; d <= last; d += 10) d];
    final name = tr('{decade}s', {'decade': '${era.decade}'});
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (decades.length > 1) ...[
                Semantics(
                  label: tr(
                    'Listening time by release decade, most in the {decade}',
                    {'decade': name},
                  ),
                  child: ExcludeSemantics(
                    child: _Bars(
                      values: [for (final d in decades) times[d] ?? 0],
                      height: 72,
                      gap: 8,
                      labels: [
                        for (final d in decades)
                          tr('{decade}s', {
                            'decade': (d % 100).toString().padLeft(2, '0'),
                          }),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _Fact(
                label: tr('Most played decade'),
                value:
                    '$name · '
                    '${profilePercent(era.milliseconds / sound.decadeMilliseconds)}',
              ),
              const SizedBox(height: 4),
              Text(
                tr('For songs whose release year your Library knows.'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// How the heard songs are stored: Hi-Res, lossless or lossy, and the
/// format played most.
class _SoundCard extends StatelessWidget {
  const _SoundCard({required this.sound});

  final ProfileSound sound;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final format = sound.formats.firstOrNull;
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: _PartsChart(
            total: sound.qualityMilliseconds,
            label: tr('Share of listening time by sound quality'),
            note: tr(
              'Share of your listening time, for songs whose file your Library knows.',
            ),
            parts: [
              for (final tier in ProfileQuality.values)
                if ((sound.quality[tier] ?? 0) > 0)
                  (
                    label: profileQualityName(tier),
                    milliseconds: sound.quality[tier]!,
                    color: profileQualityColor(
                      theme.brightness,
                      tier,
                      lossy: theme.colorScheme.outline,
                    ),
                  ),
            ],
            footer: [
              if (format != null) ...[
                const SizedBox(height: 6),
                _Fact(
                  label: tr('Most played format'),
                  value:
                      '${format.name} · '
                      '${profilePercent(format.milliseconds / sound.qualityMilliseconds)}',
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

String _daypart(BuildContext context, ProfileDaypart part) => switch (part) {
  ProfileDaypart.morning => tr('Morning'),
  ProfileDaypart.afternoon => tr('Afternoon'),
  ProfileDaypart.evening => tr('Evening'),
  ProfileDaypart.night => tr('Night'),
};

/// Songs played on at each hour, the busiest part of the day and how many
/// were not skipped, from the sessions the player learned from. Hidden
/// while it has too few.
class _TimeOfDaySection extends ConsumerWidget {
  const _TimeOfDaySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rhythm = ref.watch(profileRhythmProvider).value;
    final peak = rhythm?.peakHour;
    final part = rhythm?.daypart;
    if (rhythm == null || rhythm.isEmpty || peak == null || part == null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final format = DateFormat.j(dateLanguage);
    String hour(int value) => format.format(DateTime(2024, 1, 1, value));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(tr('Time of day')),
        SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: tr(
                      'Songs played at each hour of the day, most at {hour}',
                      {'hour': hour(peak)},
                    ),
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Bars(values: rhythm.hours, height: 64, gap: 2),
                          const SizedBox(height: 6),
                          // Midnight, then every six hours to midnight again.
                          _Axis(
                            labels: [
                              for (final value in const [0, 6, 12, 18, 0])
                                hour(value),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Fact(
                    label: tr('Most active'),
                    value: _daypart(context, part),
                  ),
                  _Fact(label: tr('Busiest hour'), value: hour(peak)),
                  _Fact(
                    label: tr('Songs not skipped'),
                    value: profilePercent(rhythm.throughShare),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      '{count, plural, =1{From your last song.} other{From your last {count} songs.}}',
                      {'count': rhythm.playedThrough + rhythm.skipped},
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
