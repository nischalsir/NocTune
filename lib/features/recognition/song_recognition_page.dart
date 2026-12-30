// Mornye's song recognition page (lib/screens/music_recognition_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's pages, library,
// wishlist and player.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass_tap.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/search_rows.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/song_recognition.dart';
import '../home/home_shelves.dart';
import '../library/song_match.dart';
import '../library/wishlist.dart';
import '../search/online_results.dart' show ResultCover;
import '../settings/settings_actions.dart';
import '../settings/settings_page_frame.dart';
import 'song_recognition_controller.dart';

/// Opens the page and starts listening. Resolves to what to search for when
/// the user wants to look for the song.
Future<String?> openSongRecognition(BuildContext context) => Navigator.of(
  context,
).push(SteadyPageRoute<String>(builder: (_) => const SongRecognitionPage()));

/// Names a song playing nearby, and lists those named before.
class SongRecognitionPage extends ConsumerStatefulWidget {
  const SongRecognitionPage({super.key});

  @override
  ConsumerState<SongRecognitionPage> createState() =>
      _SongRecognitionPageState();
}

class _SongRecognitionPageState extends ConsumerState<SongRecognitionPage> {
  late final AppLifecycleListener _lifecycle;

  /// Set while the system's settings are open for the microphone.
  bool _inSettings = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _listen();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onResume() {
    if (!_inSettings) return;
    _inSettings = false;
    if (ref.read(songRecognitionProvider).phase == RecognitionPhase.denied) {
      _listen();
    }
  }

  void _listen() {
    // It would only hear the song NocTune plays itself.
    if (ref.read(playbackStateProvider).value?.playing ?? false) {
      unawaited(ref.read(audioHandlerProvider).pause());
    }
    unawaited(ref.read(songRecognitionProvider.notifier).start());
  }

  void _openSettings() {
    _inSettings = true;
    unawaited(ref.read(songMicrophoneProvider).openSettings());
  }

  Future<void> _clear(BuildContext context) async {
    final confirmed = await confirmSetting(
      context,
      title: tr('Clear identified songs?'),
      message: [tr('Every song leaves this list.')],
      confirm: tr('Clear'),
    );
    if (confirmed) ref.read(recognizedSongsProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    // Only the microphone follows the sound.
    final (phase, song, failure, blocked, busy) = ref.watch(
      songRecognitionProvider.select(
        (state) =>
            (state.phase, state.song, state.failure, state.blocked, state.busy),
      ),
    );
    final history = ref.watch(recognizedSongsProvider);
    final (icon, title, message) = switch (phase) {
      RecognitionPhase.noMatch => (
        CupertinoIcons.music_note,
        tr('No match found'),
        tr("Try again closer to the music, or when it's louder."),
      ),
      RecognitionPhase.quiet => (
        CupertinoIcons.speaker_slash,
        tr("Couldn't hear the music"),
        tr('Move closer to the music and try again.'),
      ),
      RecognitionPhase.noMicrophone => (
        CupertinoIcons.mic_slash,
        tr('Microphone unavailable'),
        tr('No microphone is available, or another app is using it.'),
      ),
      RecognitionPhase.denied => (
        CupertinoIcons.mic_slash,
        tr('Microphone access is off'),
        tr('NocTune uses the microphone only while you identify a song.'),
      ),
      _ => switch (failure) {
        RecognitionFailure.rateLimited => (
          CupertinoIcons.clock,
          tr('Too many tries'),
          tr('Wait a minute, then try again.'),
        ),
        RecognitionFailure.unavailable => (
          CupertinoIcons.exclamationmark_circle,
          tr('Identification unavailable'),
          tr("The recognition service didn't answer. Try again later."),
        ),
        _ => (
          CupertinoIcons.wifi_slash,
          tr('No connection'),
          tr('Check your internet connection and try again.'),
        ),
      },
    };
    final stage = switch (phase) {
      RecognitionPhase.idle => _Idle(onListen: _listen),
      RecognitionPhase.listening || RecognitionPhase.searching => _Listening(
        searching: phase == RecognitionPhase.searching,
        onCancel: ref.read(songRecognitionProvider.notifier).cancel,
      ),
      RecognitionPhase.found => _Found(song: song!, onListen: _listen),
      _ => _Message(
        icon: icon,
        title: title,
        message: message,
        action: blocked
            ? MornyeActionButton(
                icon: CupertinoIcons.settings,
                label: tr('Open Settings'),
                onPressed: _openSettings,
              )
            : MornyeActionButton(
                icon: CupertinoIcons.mic_fill,
                label: phase == RecognitionPhase.denied
                    ? tr('Allow Microphone')
                    : tr('Try Again'),
                onPressed: _listen,
              ),
      ),
    };

    return SettingsPageFrame(
      title: tr('Identify Song'),
      actions: [
        if (history.isNotEmpty && !busy)
          Builder(
            builder: (context) => HomeRoundButton(
              CupertinoIcons.trash,
              label: tr('Clear identified songs'),
              onTap: () => _clear(context),
              blurBackdrop: true,
            ),
          ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(homeInset, 8, homeInset, 16),
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : MotionPace.duration(const Duration(milliseconds: 200)),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeOut.flipped,
            // What leaves fades over the room of what comes.
            layoutBuilder: (current, previous) => Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.topCenter,
              children: [
                for (final child in previous)
                  Positioned(top: 0, left: 0, right: 0, child: child),
                ?current,
              ],
            ),
            child: KeyedSubtree(
              // Listening turns into searching in place.
              key: ValueKey((
                phase == RecognitionPhase.searching
                    ? RecognitionPhase.listening
                    : phase,
                song?.historyKey,
              )),
              child: stage,
            ),
          ),
        ),
        if (history.isNotEmpty) ...[
          MornyeResultHeading(tr('Recently identified')),
          for (final song in history)
            Opacity(
              key: ValueKey(song.historyKey),
              opacity: busy ? 0.5 : 1,
              child: Builder(
                builder: (row) => MornyeResultRow(
                  cover: ResultCover(path: song.coverUrl),
                  title: song.title,
                  subtitle: song.artist,
                  margin: homeInset,
                  onTap: () {
                    ref.read(songRecognitionProvider.notifier).show(song);
                    // The song is shown at the top.
                    Scrollable.of(row).position.jumpTo(0);
                  },
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// The large round microphone. While it listens, the time runs around it and
/// a halo follows how loud it is.
class _Microphone extends StatelessWidget {
  const _Microphone({this.onTap, this.progress, this.level = 0});

  /// Null while it is listening.
  final VoidCallback? onTap;

  /// Null while the last answer is awaited.
  final double? progress;
  final double level;

  static const _size = 152.0;
  static const _ring = 200.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final disc = Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: colors.primary),
      child: LookIcon(CupertinoIcons.mic_fill, size: 64, color: colors.onPrimary),
    );
    final onTap = this.onTap;
    return SizedBox.square(
      dimension: _ring,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (onTap != null)
            GlassTap(
              radius: _size / 2,
              label: tr('Start listening'),
              onTap: onTap,
              child: disc,
            )
          else ...[
            AnimatedScale(
              scale: still ? 1 : 1 + 0.3 * level,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              child: Container(
                width: _size,
                height: _size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primary.withValues(alpha: 0.16),
                ),
              ),
            ),
            SizedBox.square(
              dimension: _ring,
              child: CircularProgressIndicator(
                value: progress ?? (still ? 1 : null),
                strokeWidth: 4,
                strokeCap: StrokeCap.round,
                backgroundColor: colors.onSurface.withValues(alpha: 0.1),
              ),
            ),
            disc,
          ],
        ],
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words(this.title, this.message);

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Idle extends StatelessWidget {
  const _Idle({required this.onListen});

  final VoidCallback onListen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const SizedBox(height: 24),
        _Microphone(onTap: onListen),
        const SizedBox(height: 24),
        _Words(
          tr("What's playing?"),
          tr('Hold your phone near the music, then tap to listen.'),
        ),
        const SizedBox(height: 16),
        Text(
          tr(
            'A sound fingerprint is sent to Shazam to find the song. The '
            'recording stays on your phone.',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Listening extends StatelessWidget {
  const _Listening({required this.searching, required this.onCancel});

  final bool searching;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SizedBox(height: 24),
      RepaintBoundary(
        child: Consumer(
          builder: (context, ref, _) {
            final state = ref.watch(songRecognitionProvider);
            return _Microphone(
              progress: state.phase == RecognitionPhase.listening
                  ? state.progress
                  : null,
              level: state.level,
            );
          },
        ),
      ),
      const SizedBox(height: 24),
      Semantics(
        liveRegion: true,
        child: _Words(
          searching ? tr('Searching…') : tr('Listening…'),
          searching
              ? tr('This one takes a little longer.')
              : tr('Keep the music playing near your phone.'),
        ),
      ),
      const SizedBox(height: 24),
      MornyeActionButton(
        kind: MornyeActionKind.glass,
        icon: CupertinoIcons.xmark,
        label: tr('Cancel'),
        onPressed: onCancel,
      ),
    ],
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Column(
        children: [
          const SizedBox(height: 48),
          Container(
            width: 86,
            height: 86,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.surfaceContainerHighest,
            ),
            child: LookIcon(icon, size: 40, color: colors.primary),
          ),
          const SizedBox(height: 24),
          _Words(title, message),
          const SizedBox(height: 24),
          action,
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _Found extends ConsumerWidget {
  const _Found({required this.song, required this.onListen});

  final RecognizedSong song;
  final VoidCallback onListen;

  /// The library's copy, by the name as it is, then without what the service
  /// adds to it.
  Track? _owned(List<Track> library) {
    final matcher = SongMatcher(library);
    Track? find(String title) => matcher.find((
      title: title,
      artist: song.artist,
      album: song.album ?? '',
      path: null,
    ));
    return find(song.title) ?? find(song.plainTitle);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(allTracksProvider);
    final owned = _owned(library.value ?? const []);
    final wish = WishedSong(
      title: song.title,
      artist: song.artist,
      album: song.album ?? '',
      coverUrl: song.coverUrl,
    );
    final wished = ref
        .watch(wishlistProvider)
        .any((other) => other.key == wish.key);
    final details = [
      if (song.album case final album?) (tr('Album'), album),
      if (song.release case final release?) (tr('Released'), release),
      if (song.genre case final genre?) (tr('Genre'), genre),
      if (song.label case final label?) (tr('Label'), label),
      if (song.isrc case final isrc?) (tr('ISRC'), isrc),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Center(child: Artwork(path: song.coverUrl, size: 200, radius: 12)),
        const SizedBox(height: 16),
        Semantics(liveRegion: true, child: _Words(song.title, song.artist)),
        const SizedBox(height: 24),
        if (owned != null)
          MornyeActionButton(
            icon: CupertinoIcons.play_fill,
            label: tr('Play from your library'),
            onPressed: () => ref.read(audioHandlerProvider).playTracks([owned]),
          )
        else ...[
          MornyeActionButton(
            icon: CupertinoIcons.search,
            label: tr('Search in NocTune'),
            onPressed: library.isLoading
                ? null
                : () => Navigator.of(context).pop(song.searchQuery),
          ),
          const SizedBox(height: 8),
          MornyeActionButton(
            kind: MornyeActionKind.glass,
            icon: wished ? CupertinoIcons.star_fill : CupertinoIcons.star,
            label: wished ? tr('On your wishlist') : tr('Add to wishlist'),
            onPressed: () {
              final wishlist = ref.read(wishlistProvider.notifier);
              wished ? wishlist.remove([wish]) : wishlist.add([wish]);
            },
          ),
        ],
        if (song.webUrl case final url?) ...[
          const SizedBox(height: 8),
          MornyeActionButton(
            kind: MornyeActionKind.glass,
            icon: CupertinoIcons.arrow_up_right_square,
            label: tr('Open in Shazam'),
            onPressed: () => openSettingsLink(
              context,
              url,
              fallback: tr("Couldn't open the link: {url}", {'url': url}),
            ),
          ),
        ],
        const SizedBox(height: 8),
        MornyeActionButton(
          kind: MornyeActionKind.glass,
          icon: CupertinoIcons.mic,
          label: tr('Listen again'),
          onPressed: onListen,
        ),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 24),
          SettingsGroup(
            margin: EdgeInsets.zero,
            children: [
              for (final (name, value) in details)
                SettingsItem(title: name, subtitle: value),
            ],
          ),
        ],
      ],
    );
  }
}
