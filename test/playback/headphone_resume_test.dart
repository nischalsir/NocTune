// ignore_for_file: experimental_member_use

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/headphone_resume.dart';

AudioDevice _device(String id, AudioDeviceType type) =>
    AudioDevice(id: id, name: id, isInput: false, isOutput: true, type: type);

final _speaker = _device('speaker', AudioDeviceType.builtInSpeaker);
final _car = _device('car', AudioDeviceType.bluetoothA2dp);
final _wired = _device('wired', AudioDeviceType.wiredHeadphones);

class _Session extends Fake implements AudioSession {
  Set<AudioDevice> devices = {_speaker};

  @override
  Future<Set<AudioDevice>> getDevices({
    bool includeInputs = true,
    bool includeOutputs = true,
  }) async => devices;

  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      const Stream.empty();
}

void main() {
  late bool playing;
  late DateTime now;
  late _Session session;
  late HeadphoneResumer resumer;
  setUp(() {
    playing = false;
    now = DateTime(2026, 12, 29, 9);
    session = _Session();
    resumer = HeadphoneResumer(
      isPlaying: () => playing,
      canResume: () => true,
      pause: () async => playing = false,
      play: () => playing = true,
      now: () => now,
    );
  });

  test('off does nothing', () {
    resumer.devicesChanged({_speaker});
    resumer.devicesChanged({_speaker, _car});
    expect(playing, isFalse);
  });

  group('always', () {
    setUp(() => resumer.configure(HeadphoneResume.always, session: session));

    test('plays on a connection and pauses as the last one goes', () {
      resumer.devicesChanged({_speaker, _car});
      expect(playing, isTrue);
      resumer.devicesChanged({_speaker, _car, _wired});
      resumer.devicesChanged({_speaker, _wired});
      expect(playing, isTrue);
      resumer.devicesChanged({_speaker});
      expect(playing, isFalse);
    });
  });

  test('headphones that were on already start nothing', () async {
    session.devices = {_speaker, _car};
    await resumer.configure(HeadphoneResume.always, session: session);
    resumer.devicesChanged({_speaker, _car});
    expect(playing, isFalse);
  });

  group('reconnect', () {
    setUp(() async {
      session.devices = {_speaker, _car};
      await resumer.configure(HeadphoneResume.reconnect, session: session);
    });

    void lose() {
      resumer.noisyPause();
      resumer.devicesChanged({_speaker});
    }

    test('goes on after a lost connection', () {
      lose();
      now = now.add(const Duration(minutes: 29));
      resumer.devicesChanged({_speaker, _car});
      expect(playing, isTrue);
    });

    test('not after half an hour', () {
      lose();
      now = now.add(const Duration(minutes: 31));
      resumer.devicesChanged({_speaker, _car});
      expect(playing, isFalse);
    });

    test('not when the listener paused', () {
      lose();
      resumer.cancel();
      resumer.devicesChanged({_speaker, _car});
      expect(playing, isFalse);
    });

    test('not on a plain connection', () {
      resumer.devicesChanged({_speaker});
      resumer.devicesChanged({_speaker, _car});
      expect(playing, isFalse);
    });
  });
}
