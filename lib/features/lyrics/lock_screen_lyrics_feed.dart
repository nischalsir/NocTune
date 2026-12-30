import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/lyrics/lock_screen_lyrics.dart';
import '../playback/playback_mapping.dart';
import '../playback/player_widget.dart';
import 'lyrics_settings.dart';
import 'lyrics_source.dart';
import 'shown_lyrics.dart';

/// What shows the line being sung on the lock screen, where the system has
/// one. Null in tests.
final lockScreenLyricsProvider = Provider<LockScreenLyrics?>((ref) => null);

/// Gives the lock screen the lyrics of the song that plays, for as long as
/// they are to show there.
final lockScreenLyricsFeedProvider = Provider<void>((ref) {
  final screen = ref.watch(lockScreenLyricsProvider);
  if (screen == null) return;
  ref.listen(lyricsSettingsProvider, (_, settings) {
    screen
      ..keepTitle = settings.lockScreenLyricsKeepTitle
      ..inNotification = settings.lockScreenLyricsInNotification
      ..inWidget = settings.lockScreenLyricsInWidget
      ..enabled = settings.lockScreenLyrics;
  }, fireImmediately: true);
  if (!ref.watch(lyricsSettingsProvider.select((s) => s.lockScreenLyrics))) {
    return;
  }
  final item = ref.watch(currentMediaItemProvider).value;
  if (item == null) return;
  _follow(ref, screen, item);
});

/// Gives the player widget the lyrics of the song that plays, while one on the
/// home screen is large enough to show them.
final widgetLyricsFeedProvider = Provider<void>((ref) {
  widgetWantsLyrics.addListener(ref.invalidateSelf);
  ref.onDispose(() => widgetWantsLyrics.removeListener(ref.invalidateSelf));
  final item = widgetWantsLyrics.value
      ? ref.watch(currentMediaItemProvider).value
      : null;
  if (item == null) {
    widgetLyrics.value = null;
    return;
  }
  final track = mediaItemToTrack(item);
  final lyrics = lockScreenVersionProvider(lyricsKeyOf(track));
  void send() {
    final found = ref.read(lyrics).value;
    final delay = Duration(
      milliseconds: -ref.read(lyricsTimingProvider(track.id)),
    );
    final lines = [
      if (found != null && found.synced)
        for (final line in songLyricsOf(found).lines)
          if (!line.isBackground)
            (time: line.time + delay, text: line.text.trim()),
    ];
    widgetLyrics.value = lines.isEmpty ? null : (id: item.id, lines: lines);
  }

  ref
    ..listen(lyrics, (_, _) => send())
    ..listen(lyricsTimingProvider(track.id), (_, _) => send());
  send();
});

void _follow(Ref ref, LockScreenLyrics screen, MediaItem item) {
  final track = mediaItemToTrack(item);
  final lyrics = lockScreenVersionProvider(lyricsKeyOf(track));
  void send() {
    final found = ref.read(lyrics).value;
    screen.setLyrics(
      item.id,
      found == null || !found.synced ? const [] : songLyricsOf(found).lines,
      Duration(milliseconds: -ref.read(lyricsTimingProvider(track.id))),
    );
  }

  ref
    ..listen(lyrics, (_, _) => send())
    ..listen(lyricsTimingProvider(track.id), (_, _) => send());
  send();
}
