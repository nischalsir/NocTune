import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/mute_pause.dart';

void main() {
  late StreamController<double> volumes;
  late MutePause mute;
  var playing = false;

  setUp(() {
    playing = true;
    volumes = StreamController<double>.broadcast(sync: true);
    mute = MutePause(
      isPlaying: () => playing,
      canResume: () => true,
      pause: () async => playing = false,
      play: () => playing = true,
    )..follow(volumes.stream);
  });
  tearDown(() => volumes.close());

  test('pauses at zero and plays on when the volume is raised', () {
    volumes.add(0);
    expect(playing, isFalse);
    volumes.add(0.3);
    expect(playing, isTrue);
  });

  test('a pause of the listener stays', () {
    volumes.add(0);
    mute.cancel();
    volumes.add(0.3);
    expect(playing, isFalse);
  });

  test('asked to play a second time, it plays in silence', () {
    void ask() {
      mute.manualPlaybackRequested();
      playing = true;
      mute.playbackStarted();
    }

    volumes.add(0);
    ask();
    expect(playing, isTrue);
    volumes.add(0);
    expect(playing, isTrue);
    // Raised once, the next time it is muted counts again.
    volumes
      ..add(0.5)
      ..add(0);
    expect(playing, isFalse);
  });

  test('turned off, it leaves the music alone', () {
    mute.follow(null);
    volumes.add(0);
    expect(playing, isTrue);
  });
}
