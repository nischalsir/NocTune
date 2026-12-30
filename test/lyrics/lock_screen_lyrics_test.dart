import 'dart:async';

import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/lyrics/lock_screen_lyrics.dart';
import 'package:noctune/third_party/mornye/lyrics/lyric_model.dart';

class _Session extends AudioServicePlatform {
  final titles = <String>[];
  final artists = <String?>[];

  @override
  Future<void> setMediaItem(SetMediaItemRequest request) async {
    titles.add(request.mediaItem.title);
    artists.add(request.mediaItem.artist);
  }

  @override
  Future<void> setState(SetStateRequest request) async {}
}

void main() {
  const item = MediaItemMessage(id: 'a', title: 'Song', artist: 'Artist');
  const lines = [
    LyricLine(time: Duration(seconds: 1), text: 'First'),
    LyricLine(time: Duration(seconds: 10), text: 'Second'),
  ];

  late _Session session;
  late StreamController<bool> locked;
  late ValueNotifier<PlacedLyricLine?> widget;
  late LockScreenLyrics screen;

  setUp(() {
    session = _Session();
    locked = StreamController<bool>.broadcast(sync: true);
    widget = ValueNotifier(null);
    screen = LockScreenLyrics(
      session,
      lockScreen: () => locked.stream,
      screenOn: () => const Stream.empty(),
      widgetLine: widget,
    );
  });
  tearDown(() {
    screen.enabled = false;
    locked.close();
  });

  Future<void> play(Duration at) async {
    await screen.setMediaItem(const SetMediaItemRequest(mediaItem: item));
    await screen.setState(
      SetStateRequest(
        state: PlaybackStateMessage(
          processingState: AudioProcessingStateMessage.ready,
          playing: true,
          updatePosition: at,
          updateTime: DateTime.now(),
        ),
      ),
    );
  }

  test('off, the song keeps its title', () async {
    screen.setLyrics('a', lines, Duration.zero);
    await play(const Duration(seconds: 11));
    locked.add(true);
    expect(session.titles, ['Song']);
  });

  testWidgets('the line shows while the lock screen does', (tester) async {
    screen.enabled = true;
    await play(const Duration(seconds: 11));
    screen.setLyrics('a', lines, Duration.zero);
    expect(session.titles.last, 'Song');

    locked.add(true);
    await tester.pump(const Duration(seconds: 1));
    expect(session.titles.last, 'Second');
    expect(widget.value, isNull);

    screen.keepTitle = true;
    await tester.pump(const Duration(seconds: 1));
    expect((session.titles.last, session.artists.last), ('Song', 'Second'));

    locked.add(false);
    await tester.pump(const Duration(seconds: 1));
    expect((session.titles.last, session.artists.last), ('Song', 'Artist'));
    screen.enabled = false;
  });

  testWidgets('the notification and the widget follow when asked to', (
    tester,
  ) async {
    screen
      ..enabled = true
      ..inWidget = true;
    // The lyrics may be there before the song is.
    screen.setLyrics('a', lines, const Duration(seconds: 2));
    await play(const Duration(seconds: 11));
    await tester.pump(const Duration(seconds: 1));
    // Two seconds later than they say: the second line is still to come.
    expect(widget.value?.text, 'First');
    expect(session.titles.last, 'Song');

    screen.inNotification = true;
    await tester.pump(const Duration(seconds: 1));
    expect(session.titles.last, 'First');

    // Another song's lyrics are not this one's.
    await screen.setMediaItem(
      const SetMediaItemRequest(
        mediaItem: MediaItemMessage(id: 'b', title: 'Other'),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(session.titles.last, 'Other');
    expect(widget.value, isNull);
    screen.enabled = false;
  });
}
