import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/lyrics/lock_screen_lyrics.dart';
import '../playback/playback_mapping.dart';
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
