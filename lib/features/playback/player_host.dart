// The names Mornye's player parts ask for what plays, and the sleep timer's
// time left (lib/widgets/player_kinds/player_kind_state.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// everything comes from NocTune's own player, and only songs play.

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../settings/settings_page_frame.dart';
import 'noc_audio_handler.dart';
import 'playback_options.dart';
import 'sleep_timer.dart';
import 'sleep_timer_sheet.dart' show sleepStateProvider;

/// The queue in the order it plays.
final playQueueProvider = Provider<List<MediaItem>>((ref) {
  final queue = ref.watch(queueProvider).value ?? const <MediaItem>[];
  final order = ref.watch(playOrderProvider).order;
  return List.unmodifiable([
    for (final index in order)
      if (index < queue.length) queue[index],
  ]);
});

/// How far along [playQueueProvider] the current song is, or -1.
final currentQueueIndexProvider = Provider<int>(
  (ref) => ref.watch(playOrderProvider).at,
);

final playbackPlayingProvider = Provider<bool>(
  (ref) => ref.watch(
    playbackStateProvider.select((state) => state.value?.playing ?? false),
  ),
);

final playbackLoadingProvider = Provider<bool>(
  (ref) => ref.watch(
    playbackStateProvider.select((state) {
      final processing = state.value?.processingState;
      return processing == AudioProcessingState.loading ||
          processing == AudioProcessingState.buffering;
    }),
  ),
);

enum SleepTimerMode { off, timed, endOfItem }

/// How the sleep timer will stop playback.
final playerSleepModeProvider = Provider<SleepTimerMode>(
  (ref) => _modeOf(ref.watch(sleepStateProvider)),
);

SleepTimerMode _modeOf(SleepState state) => state.endOfSong
    ? SleepTimerMode.endOfItem
    : state.endsAt == null
    ? SleepTimerMode.off
    : SleepTimerMode.timed;

/// When a timed sleep timer pauses playback; null without one.
final playerSleepEndProvider = Provider<DateTime?>(
  (ref) => ref.watch(sleepStateProvider).endsAt,
);

/// What is left until [end], counted up to whole minutes and, in the last
/// one, to whole seconds.
Duration sleepTimerLeft(DateTime end) {
  final left = end.difference(DateTime.now());
  if (left <= Duration.zero) return Duration.zero;
  final unit = _sleepUnit(left);
  return unit * (left.inMicroseconds / unit.inMicroseconds).ceil();
}

Duration _sleepUnit(Duration left) => left > const Duration(minutes: 1)
    ? const Duration(minutes: 1)
    : const Duration(seconds: 1);

/// [sleepTimerLeft] of a timed sleep timer; null without one. Wakes only
/// when that changes: once a minute, then every second of the last one.
final playerSleepLeftProvider = Provider.autoDispose<Duration?>((ref) {
  final end = ref.watch(playerSleepEndProvider);
  if (end == null) return null;
  final shown = sleepTimerLeft(end);
  if (shown > Duration.zero) {
    final next = shown - _sleepUnit(shown);
    final timer = Timer(
      end.difference(DateTime.now()) - next + const Duration(milliseconds: 5),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);
  }
  return shown;
});

/// The time left of the song an end-of-song sleep timer waits for, and its
/// whole length; null for any other timer. It follows whole seconds of the
/// position.
final playerSleepRestProvider =
    Provider.autoDispose<({Duration left, Duration total})?>((ref) {
      if (ref.watch(playerSleepModeProvider) != SleepTimerMode.endOfItem) {
        return null;
      }
      final total =
          ref.watch(
            currentMediaItemProvider.select((state) => state.value?.duration),
          ) ??
          Duration.zero;
      if (total <= Duration.zero) return null;
      final position = Duration(
        seconds: ref.watch(
          playbackPositionProvider.select(
            (position) => position.value?.inSeconds ?? 0,
          ),
        ),
      );
      final left = total - position;
      return (left: left < Duration.zero ? Duration.zero : left, total: total);
    });

/// Whether the sleep timer is what paused playback, until it plays again.
final playerPausedBySleepProvider = Provider<bool>((ref) {
  final paused = ref.watch(audioHandlerProvider).sleepTimer.pausedMusic;
  paused.addListener(ref.invalidateSelf);
  ref.onDispose(() => paused.removeListener(ref.invalidateSelf));
  return paused.value;
});

/// The whole seconds the current song has played.
final playerSecondsProvider = Provider<int>(
  (ref) => ref.watch(
    playbackPositionProvider.select(
      (position) => position.value?.inSeconds ?? 0,
    ),
  ),
);

/// "2:05", or "1:02:05" from an hour on.
String formatPlayerClock(num seconds) {
  final total = seconds.round().clamp(0, 1 << 31);
  final hours = total ~/ 3600;
  final minutes = total ~/ 60 % 60;
  final secs = (total % 60).toString().padLeft(2, '0');
  if (hours == 0) return '${total ~/ 60}:$secs';
  return '$hours:${minutes.toString().padLeft(2, '0')}:$secs';
}

/// What a control of the player does, by the places of [playQueueProvider].
final musicPlayerControllerProvider = Provider<MusicPlayerController>(
  MusicPlayerController.new,
);

class MusicPlayerController {
  MusicPlayerController(this._ref);

  final Ref _ref;

  NocAudioHandler get _handler => _ref.read(audioHandlerProvider);

  void play() => unawaited(_handler.play());
  void pause() => unawaited(_handler.pause());
  void togglePlayPause(bool playing) => playing ? pause() : play();
  void next() => unawaited(_handler.skipToNext());
  void previous() => unawaited(_handler.skipToPrevious());
  void seek(Duration position) => unawaited(_handler.seek(position));

  void setShuffle(bool on) => unawaited(
    _handler.setShuffleMode(
      on ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    ),
  );

  void setRepeatMode(AudioServiceRepeatMode mode) =>
      unawaited(_handler.setRepeatMode(mode));

  void setAutoplay(bool on) => _ref
      .read(playbackOptionsProvider.notifier)
      .change((options) => options.copyWith(autoplay: on));

  void setQueueLocked(bool locked) => _ref
      .read(playbackOptionsProvider.notifier)
      .change((options) => options.copyWith(queueLocked: locked));

  /// Plays the song that is [at]th in the order.
  void skipToQueueItem(int at) {
    final order = _handler.playOrder;
    if (at < order.length) unawaited(_handler.skipToQueueItem(order[at]));
  }

  void moveQueueItem(int from, int to) =>
      unawaited(_handler.moveInPlayOrder(from, to));

  /// Takes [item] out of the queue. The result puts it back.
  VoidCallback? takeQueuedItem(MediaItem item) {
    final at = _ref
        .read(playQueueProvider)
        .indexWhere((other) => identical(other, item));
    if (at < 0) return null;
    final putBack = _handler.takeOutOfPlayOrder(at);
    return () => unawaited(putBack());
  }

  /// Empties what comes after the current song.
  void clearUpNext() {
    final order = _handler.playOrder;
    final at = _ref.read(currentQueueIndexProvider);
    unawaited(_handler.removeQueueItemsAt(order.skip(at + 1).toList()));
  }

  // The sleep timer.

  SleepTimer get _sleep => _handler.sleepTimer;

  SleepTimerMode get sleepTimerMode => _modeOf(_sleep.state.value);
  DateTime? get sleepTimerEndsAt => _sleep.state.value.endsAt;

  /// Only Android's player can stop exactly where a song ends.
  bool get canSleepAtItemEnd => defaultTargetPlatform == TargetPlatform.android;

  void setSleepTimer(Duration length) => _sleep.start(length);

  /// Puts the end [more] later.
  void extendSleepTimer(Duration more) {
    final end = sleepTimerEndsAt;
    if (end != null) _sleep.start(end.difference(DateTime.now()) + more);
  }

  void setSleepTimerEndOfSong() => _sleep.startEndOfSong();
  void cancelSleepTimer() => _sleep.cancel();
}

/// "Playback pauses when this song ends".
String get playerSleepItemEndSet => tr('Playback pauses when this song ends');

/// Shows [text] at the foot of the page.
void showPlayerMessage(
  BuildContext context,
  String text, {
  VoidCallback? undo,
}) => showSettingsMessage(
  context,
  text,
  action: undo == null
      ? null
      : SnackBarAction(label: tr('Undo'), onPressed: undo),
);

/// The Material player's own choices.
const playerShowsVolumeOption = KeptOption('player_shows_volume', false);
const landscapeLyricsArtworkOption = KeptOption(
  'landscape_lyrics_artwork',
  false,
);
const compactPlayerOption = KeptOption('compact_player', false);

final playerShowsVolumeProvider = Provider<bool>(
  (ref) => ref.watch(keptOptionsProvider).of(playerShowsVolumeOption),
);
final landscapeLyricsArtworkProvider = Provider<bool>(
  (ref) => ref.watch(keptOptionsProvider).of(landscapeLyricsArtworkOption),
);
final compactPlayerProvider = Provider<bool>(
  (ref) => ref.watch(keptOptionsProvider).of(compactPlayerOption),
);
